import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../utils/common/cairo_time.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../widgets/profile/person_picture.dart';
import 'profile_screen.dart';

//===================================================
// PROFILE VIEWS (the Super Admin's own profile ⋮ menu)
//
// Who opened your profile, how many times, and the date
// and time of each visit. Visits are saved one record per
// visitor and day (profileVisits/{day}_{visitor}_{you})
// with a count and the time of every visit; records from
// before 10 December 2026 have only one time per day.
//===================================================

/// One person's visits to the profile.
class ProfileVisitor {
  ProfileVisitor(this.uid);

  final String uid;
  int visits = 0;
  final List<DateTime> times = <DateTime>[];

  DateTime? get last => times.isEmpty ? null : times.first;
}

/// Turns profileVisits records into visitors, most recent
/// visitor first; each visitor's times newest first.
List<ProfileVisitor> groupProfileVisits(Iterable<Map<String, dynamic>> records) {
  final Map<String, ProfileVisitor> byUid = <String, ProfileVisitor>{};
  for (final Map<String, dynamic> data in records) {
    final String uid = (data['visitorUid'] ?? '').toString();
    if (uid.isEmpty) continue;
    final ProfileVisitor visitor = byUid.putIfAbsent(uid, () => ProfileVisitor(uid));
    final List<DateTime> times = <DateTime>[
      for (final Object? t in (data['visits'] as List<dynamic>? ?? const <dynamic>[]))
        if (t is Timestamp) t.toDate(),
    ];
    if (times.isEmpty && data['at'] is Timestamp) {
      times.add((data['at'] as Timestamp).toDate());
    }
    final Object? count = data['count'];
    visitor.visits += count is num && count > 0 ? count.toInt() : (times.isEmpty ? 1 : times.length);
    visitor.times.addAll(times);
  }
  final List<ProfileVisitor> visitors = byUid.values.toList();
  for (final ProfileVisitor v in visitors) {
    v.times.sort((DateTime a, DateTime b) => b.compareTo(a));
  }
  visitors.sort((ProfileVisitor a, ProfileVisitor b) {
    final DateTime? x = a.last;
    final DateTime? y = b.last;
    if (x == null && y == null) return 0;
    if (x == null) return 1;
    if (y == null) return -1;
    return y.compareTo(x);
  });
  return visitors;
}

String profileVisitTime(DateTime time) {
  final DateTime t = CairoTime.wallClock(time);
  String two(int v) => v.toString().padLeft(2, '0');
  final int hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '${two(t.day)}/${two(t.month)}/${t.year} · $hour:${two(t.minute)} ${t.hour < 12 ? 'AM' : 'PM'}';
}

enum _Range { today, week, month, all }

class ProfileViewsScreen extends StatefulWidget {
  const ProfileViewsScreen({super.key, this.profileUid});

  /// Defaults to your own profile.
  final String? profileUid;

  @override
  State<ProfileViewsScreen> createState() => _ProfileViewsScreenState();
}

class _ProfileViewsScreenState extends State<ProfileViewsScreen> {
  static const Color _blue = Color(0xFF29B6F6);

  _Range _range = _Range.all;

  late final String _uid = widget.profileUid ?? FirebaseAuth.instance.currentUser?.uid ?? '';

  late Stream<QuerySnapshot<Map<String, dynamic>>> _visits = _watch();

  Stream<QuerySnapshot<Map<String, dynamic>>> _watch() {
    return FirebaseFirestore.instance
        .collection('profileVisits')
        .where('profileUid', isEqualTo: _uid)
        .orderBy('at', descending: true)
        .limit(1000)
        .snapshots();
  }

  DateTime? _from() {
    final DateTime now = DateTime.now();
    return switch (_range) {
      _Range.today => CairoTime.startOfDay(now),
      _Range.week => now.subtract(const Duration(days: 7)),
      _Range.month => now.subtract(const Duration(days: 30)),
      _Range.all => null,
    };
  }

  String _label(_Range range) => switch (range) {
    _Range.today => context.tr('Today'),
    _Range.week => context.tr('7 days'),
    _Range.month => context.tr('30 days'),
    _Range.all => context.tr('All time'),
  };

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr('Profile views'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _visits,
        builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
          if (snap.hasError) {
            return _Message(
              icon: Icons.wifi_off_rounded,
              text: context.tr('Could not load profile views. Please try again.'),
              action: TextButton(
                onPressed: () => setState(() => _visits = _watch()),
                child: Text(context.tr('Try again')),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final DateTime? from = _from();
          final List<Map<String, dynamic>> records = <Map<String, dynamic>>[];
          for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in snap.data!.docs) {
            final Map<String, dynamic> data = Map<String, dynamic>.of(doc.data());
            if (from != null) {
              // Keep only the visits inside the chosen period.
              final List<Timestamp> times = <Timestamp>[
                for (final Object? t in (data['visits'] as List<dynamic>? ?? const <dynamic>[]))
                  if (t is Timestamp && !t.toDate().isBefore(from)) t,
              ];
              final Object? at = data['at'];
              if (times.isEmpty) {
                if (at is! Timestamp || at.toDate().isBefore(from)) continue;
                data['count'] = 1;
              } else {
                data['visits'] = times;
                data['count'] = times.length;
              }
            }
            records.add(data);
          }
          final List<ProfileVisitor> visitors = groupProfileVisits(records);
          final int total = visitors.fold(0, (int sum, ProfileVisitor v) => sum + v.visits);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final _Range range in _Range.values)
                    ChoiceChip(
                      label: Text(_label(range)),
                      selected: _range == range,
                      onSelected: (_) => setState(() => _range = range),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  _Stat(value: '$total', label: context.tr('Views')),
                  const SizedBox(width: 10),
                  _Stat(value: '${visitors.length}', label: context.tr('People')),
                ],
              ),
              const SizedBox(height: 16),
              if (visitors.isEmpty)
                _Message(
                  icon: Icons.visibility_outlined,
                  text: context.tr('Nobody has viewed your profile in this period yet.'),
                )
              else
                for (final ProfileVisitor visitor in visitors)
                  _VisitorTile(visitor: visitor, colors: colors, accent: _blue),
            ],
          );
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(color: colors.onSurfaceVariant, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class _VisitorTile extends StatefulWidget {
  const _VisitorTile({required this.visitor, required this.colors, required this.accent});

  final ProfileVisitor visitor;
  final ColorScheme colors;
  final Color accent;

  @override
  State<_VisitorTile> createState() => _VisitorTileState();
}

class _VisitorTileState extends State<_VisitorTile> {
  late final Future<DocumentSnapshot<Map<String, dynamic>>> _user =
      FirebaseFirestore.instance.collection('users').doc(widget.visitor.uid).get();

  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final ProfileVisitor visitor = widget.visitor;
    final ColorScheme colors = widget.colors;
    final DateTime? last = visitor.last;

    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: _user,
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
        final Map<String, dynamic> data = snap.data?.data() ?? const <String, dynamic>{};
        final String fullName = (data['fullName'] ?? '').toString().trim();
        final String username = (data['username'] ?? '').toString().trim();
        final String name = fullName.isNotEmpty
            ? NubifyNames.display(fullName)
            : username.isNotEmpty
            ? username
            : context.tr('Nubify user');

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
          ),
          child: Column(
            children: <Widget>[
              ListTile(
                contentPadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                leading: GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => ProfileScreen(userId: visitor.uid)),
                  ),
                  child: PersonCircle(
                    uid: visitor.uid,
                    photoUrl: (data['photoUrl'] ?? '').toString(),
                    radius: 24,
                  ),
                ),
                title: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    UserVerifiedBadge(
                      uid: visitor.uid,
                      size: 15,
                      storedBadge: (data['verifiedBadge'] ?? '').toString(),
                    ),
                  ],
                ),
                subtitle: Text(
                  <String>[
                    if (username.isNotEmpty) '@$username',
                    context.tr(visitor.visits == 1 ? 'Viewed {count} time' : 'Viewed {count} times', {'count': visitor.visits}),
                    if (last != null) '${context.tr('Last view')}: ${profileVisitTime(last)}',
                  ].join('\n'),
                  style: TextStyle(color: colors.onSurfaceVariant, height: 1.35),
                ),
                isThreeLine: true,
                trailing: IconButton(
                  tooltip: _open ? context.tr('Hide times') : context.tr('Show every visit'),
                  icon: AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.expand_more_rounded),
                  ),
                  onPressed: () => setState(() => _open = !_open),
                ),
                onTap: () => setState(() => _open = !_open),
              ),
              AnimatedCrossFade(
                duration: const Duration(milliseconds: 200),
                crossFadeState: _open ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                firstChild: const SizedBox(width: double.infinity),
                secondChild: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      for (final DateTime time in visitor.times)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.schedule_rounded, size: 16, color: widget.accent),
                              const SizedBox(width: 8),
                              Text(profileVisitTime(time)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 44, color: colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: colors.onSurfaceVariant)),
          ?action,
        ],
      ),
    );
  }
}

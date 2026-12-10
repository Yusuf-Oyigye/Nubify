import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/games/game_table.dart';
import '../../screens/profile/profile_screen.dart';
import '../../services/admin/admin_catalog.dart';
import '../../services/games/game_catalog.dart';
import '../../services/games/game_service.dart';
import 'games_style.dart';
import '../../utils/profile/name_transliteration.dart';
import '../admin/nubify_verification_badge.dart';

//===================================================
// PLAYER GAME PROFILE
//
// Anyone's results in the Game Hub: their overall rank
// (by total wins), wins, games played and win rate, then
// every game with its own wins, rank and win rate.
// Opens from the leaderboard, the players at a table, the
// seats in a lobby and "My stats".
//
// The Super Admin's game profile is private: only they
// can open it. They can open everyone's.
//===================================================

/// Whether the signed-in person may see [uid]'s game profile.
bool canSeeGameProfile(String uid, {String? viewerUid}) {
  final String viewer = viewerUid ?? FirebaseAuth.instance.currentUser?.uid ?? '';
  return uid != nubifySuperAdminUid || viewer == nubifySuperAdminUid;
}

Future<void> showPlayerGameProfile(
  BuildContext context, {
  required String uid,
  String name = '',
  String photoUrl = '',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: GamesColors.surface,
    builder: (BuildContext sheetContext) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.88,
      ),
      child: canSeeGameProfile(uid)
          ? _PlayerGameProfile(uid: uid, name: name, photoUrl: photoUrl)
          : _PrivateGameProfile(uid: uid),
    ),
  );
}

class _PrivateGameProfile extends StatelessWidget {
  const _PrivateGameProfile({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.lock_rounded, color: GamesColors.gold, size: 44),
          const SizedBox(height: 12),
          Text(
            context.tr('This game profile is private.'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: GamesColors.ivory,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),
          GamesQuietButton(
            label: context.tr('View Nubify profile'),
            icon: Icons.person_rounded,
            onPressed: () {
              final NavigatorState navigator = Navigator.of(context);
              navigator.pop();
              unawaited(
                navigator.push<void>(
                  MaterialPageRoute<void>(builder: (_) => ProfileScreen(userId: uid)),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PlayerGameProfile extends StatefulWidget {
  const _PlayerGameProfile({
    required this.uid,
    required this.name,
    required this.photoUrl,
  });

  final String uid;
  final String name;
  final String photoUrl;

  @override
  State<_PlayerGameProfile> createState() => _PlayerGameProfileState();
}

class _PlayerGameProfileState extends State<_PlayerGameProfile> {
  late final Stream<List<GameStats>> _stats = GameService().watchPlayerStats(widget.uid);

  // Name and photo when they were not passed in.
  late final Future<Map<String, dynamic>> _user = widget.name.isNotEmpty
      ? Future<Map<String, dynamic>>.value(const <String, dynamic>{})
      : FirebaseFirestore.instance
            .collection('users')
            .doc(widget.uid)
            .get()
            .then((DocumentSnapshot<Map<String, dynamic>> d) => d.data() ?? <String, dynamic>{})
            .catchError((Object _) => <String, dynamic>{});

  void _openProfile() {
    final NavigatorState navigator = Navigator.of(context);
    navigator.pop();
    unawaited(
      navigator.push<void>(
        MaterialPageRoute<void>(builder: (_) => ProfileScreen(userId: widget.uid)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _user,
      builder: (BuildContext context, AsyncSnapshot<Map<String, dynamic>> user) {
        final Map<String, dynamic> data = user.data ?? const <String, dynamic>{};
        final String fullName = (data['fullName'] ?? '').toString().trim();
        final String username = (data['username'] ?? '').toString().trim();
        final String name = widget.name.isNotEmpty
            ? widget.name
            : fullName.isNotEmpty
            ? NubifyNames.display(fullName)
            : username.isNotEmpty
            ? username
            : context.tr('Player');
        final String photo = widget.photoUrl.isNotEmpty
            ? widget.photoUrl
            : (data['photoUrl'] ?? '').toString();

        return StreamBuilder<List<GameStats>>(
          stream: _stats,
          builder: (BuildContext context, AsyncSnapshot<List<GameStats>> snap) {
            final List<GameStats> rows = snap.data ?? const <GameStats>[];
            GameStats? rowFor(String board) {
              for (final GameStats row in rows) {
                if (row.game == board) {
                  return row;
                }
              }
              return null;
            }

            int wins = 0;
            int played = 0;
            for (final GameInfo info in GameCatalog.all) {
              final GameStats? row = rowFor(info.id);
              wins += row?.wins ?? 0;
              played += row?.played ?? 0;
            }
            final int winRate = played == 0 ? 0 : (wins * 100 / played).round();
            final String rank = GameStats.rankFor(wins);
            final Color rankColour = GamesColors.tierColor(rank);

            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    GamesAvatar(name: name, photoUrl: photo, size: 64, ring: rankColour),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          NameWithBadge(
                            uid: widget.uid,
                            text: name,
                            badgeSize: 19,
                            style: const TextStyle(
                              color: GamesColors.ivory,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 6),
                          GestureDetector(
                            onTap: () => showRankLevels(context, wins: wins),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(Icons.military_tech_rounded, color: rankColour, size: 20),
                                const SizedBox(width: 4),
                                Text(
                                  context.tr(rank),
                                  style: TextStyle(
                                    color: rankColour,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.chevron_right_rounded, color: GamesColors.muted, size: 18),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    _box(context.tr('Wins'), '$wins'),
                    _box(context.tr('Played'), '$played'),
                    _box(context.tr('Win rate'), '$winRate%'),
                  ],
                ),
                GamesSectionTitle(title: context.tr('Every game')),
                if (snap.connectionState == ConnectionState.waiting && rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator(color: GamesColors.gold)),
                  )
                else
                  for (final GameInfo info in GameCatalog.all)
                    _gameRow(
                      info,
                      rowFor(info.id),
                      info.isPool
                          ? (rowFor('pool-eightBall'), rowFor('pool-points'))
                          : null,
                    ),
                const SizedBox(height: 16),
                GamesQuietButton(
                  label: context.tr('View Nubify profile'),
                  icon: Icons.person_rounded,
                  onPressed: _openProfile,
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _box(String label, String value) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        decoration: BoxDecoration(
          color: GamesColors.background.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: GamesColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              value,
              style: const TextStyle(
                color: GamesColors.ivory,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(color: GamesColors.muted, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _gameRow(GameInfo info, GameStats? row, (GameStats?, GameStats?)? poolModes) {
    final int wins = row?.wins ?? 0;
    final String rank = GameStats.rankFor(wins);
    final String name = info.isPool ? context.tr('Pool') : info.name;
    String detail = row == null
        ? context.tr('Not played yet')
        : context.tr('{played} played · {rate}% won', {
            'played': row.played,
            'rate': row.winRate,
          });
    if (poolModes != null && row != null) {
      detail =
          '$detail\n${context.tr('8-Ball Pool')}: ${poolModes.$1?.wins ?? 0} · ${context.tr('Points Pool')}: ${poolModes.$2?.wins ?? 0}';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
      decoration: BoxDecoration(
        color: GamesColors.background.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GamesColors.line),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: info.color.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Center(child: GameGlyph(info: info, size: 24, color: GamesColors.goldSoft)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name,
                  style: const TextStyle(
                    color: GamesColors.ivory,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 3),
                Text(detail, style: const TextStyle(color: GamesColors.muted, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                context.tr('{count} wins', {'count': wins}),
                style: const TextStyle(
                  color: GamesColors.ivory,
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 4),
              GamesTag(label: context.tr(rank), color: GamesColors.tierColor(rank)),
            ],
          ),
        ],
      ),
    );
  }
}

//===================================================
// RANK LEVELS
//===================================================

Future<void> showRankLevels(BuildContext context, {required int wins}) {
  final String current = GameStats.rankFor(wins);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: GamesColors.surface,
    builder: (BuildContext sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: <Widget>[
            Text(
              context.tr('Rank levels'),
              style: const TextStyle(
                color: GamesColors.ivory,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              context.tr('Your rank goes up with every win.'),
              style: const TextStyle(color: GamesColors.muted, fontSize: 13.5),
            ),
            const SizedBox(height: 14),
            for (final (String name, int needed) in GameStats.ranks.reversed)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: name == current
                      ? GamesColors.tierColor(name).withValues(alpha: 0.14)
                      : GamesColors.background.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: name == current ? GamesColors.tierColor(name) : GamesColors.line,
                    width: name == current ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.military_tech_rounded,
                      color: GamesColors.tierColor(name),
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        context.tr(name),
                        style: TextStyle(
                          color: GamesColors.tierColor(name),
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    if (name == current)
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Text(
                          context.tr('You are here'),
                          style: const TextStyle(
                            color: GamesColors.ivory,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    Text(
                      needed == 0
                          ? context.tr('Start')
                          : context.tr('{count}+ wins', {'count': needed}),
                      style: const TextStyle(color: GamesColors.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

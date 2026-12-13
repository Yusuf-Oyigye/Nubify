import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/auth/auth_method.dart';
import '../../services/profile/profile_service.dart';
import '../profile/edit_profile_screen.dart';
import '../profile/user_connections_screen.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import '../../widgets/common/nubify_step_buttons.dart';

//===================================================
// FIRST STEPS AFTER SIGNING UP
//
// Right after a new account is created:
// 1. Follow the developer (skipped when the developer
//    has no account yet, or you are the developer).
// 2. Find friends and connect: every Nubify user in an
//    order that is random for each person.
// Then Home. Only new accounts see this: they are saved
// with onboardingDone: false (AuthMethods.signUpUser).
//===================================================

/// The developer's Nubify username (About the Developer).
const String nubifyDeveloperUsername = 'digitaldoc';

/// The developer's account (the super admin): found by
/// this id, so it works whatever the @username is.
const String nubifyDeveloperUid = 'kLMNyzE7q9eoatfHuZrXZ7sb7vb2';

class NubifyOnboardingGate extends StatefulWidget {
  const NubifyOnboardingGate({super.key, required this.child});

  /// Home.
  final Widget child;

  @override
  State<NubifyOnboardingGate> createState() => _NubifyOnboardingGateState();
}

class _NubifyOnboardingGateState extends State<NubifyOnboardingGate> {
  final String _uid = FirebaseAuth.instance.currentUser?.uid ?? '';
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _profile =
      FirebaseFirestore.instance.collection('users').doc(_uid).snapshots();

  // A brand-new profile is still being saved for a moment;
  // never keep anyone waiting longer than this.
  Timer? _giveUp;
  bool _waitedTooLong = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _giveUp = Timer(const Duration(seconds: 10), () {
      if (mounted) {
        setState(() => _waitedTooLong = true);
      }
    });
  }

  @override
  void dispose() {
    _giveUp?.cancel();
    super.dispose();
  }

  Future<void> _finish() async {
    setState(() => _finished = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(_uid).update(
        <String, dynamic>{
          'onboardingDone': true,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      );
    } catch (error) {
      debugPrint('Onboarding not saved: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_uid.isEmpty || _finished) {
      return widget.child;
    }

    // A signup on this phone is still saving the profile:
    // wait for it (however slow the phone), so the first
    // steps always come up for the new account.
    return ValueListenableBuilder<bool>(
      valueListenable: AuthMethods.signupInProgress,
      builder: (BuildContext context, bool signingUp, Widget? _) {
        if (signingUp) {
          return const _SettingUp(showMessage: true);
        }
        return _gate();
      },
    );
  }

  Widget _gate() {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _profile,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return widget.child;
        }

        final DocumentSnapshot<Map<String, dynamic>>? doc = snapshot.data;
        if (doc == null || !doc.exists) {
          if (_waitedTooLong) {
            return widget.child;
          }
          // "Setting up your account…" only when the server says the
          // profile isn't there yet (a brand-new account still saving).
          // While an existing profile is loading, just a quiet spinner.
          final bool newAccount = doc != null && !doc.metadata.isFromCache;
          return _SettingUp(showMessage: newAccount);
        }

        // Suspended or banned by an administrator.
        final String status = (doc.data()?['accountStatus'] ?? 'active').toString();
        if (status == 'suspended' || status == 'banned') {
          return _AccountBlocked(
            banned: status == 'banned',
            reason: (doc.data()?['accountStatusReason'] ?? '').toString(),
          );
        }

        // A profile saved without its details (by the old
        // signup problem: no faculty, the username as the
        // full name): add them back once, first.
        if ((doc.data()?['faculty'] ?? '').toString().trim().isEmpty) {
          return const _FinishProfile();
        }

        if (doc.data()?['onboardingDone'] == false) {
          return NubifyOnboardingFlow(uid: _uid, onFinished: _finish);
        }

        _giveUp?.cancel();
        return widget.child;
      },
    );
  }
}

//===================================================
// FINISH YOUR PROFILE (an account saved without its
// details): Edit Profile puts back the full name,
// faculty, hobbies, favourite quote and picture.
//===================================================

//===================================================
// ACCOUNT SUSPENDED OR BANNED
//===================================================

class _AccountBlocked extends StatelessWidget {
  const _AccountBlocked({required this.banned, required this.reason});

  final bool banned;
  final String reason;

  @override
  Widget build(BuildContext context) {
    final Color color = banned ? const Color(0xFFE5484D) : const Color(0xFFF59E0B);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Icon(banned ? Icons.gpp_bad_rounded : Icons.pause_circle_rounded, size: 64, color: color),
              const SizedBox(height: 18),
              Text(
                context.tr(banned ? 'Your account has been banned' : 'Your account is suspended'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text(
                context.tr(
                  banned
                      ? 'A Nubify administrator removed this account for breaking the community rules.'
                      : 'A Nubify administrator has paused this account. You can use Nubify again once it is reactivated.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, height: 1.4),
              ),
              if (reason.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                Text(
                  '${context.tr('Reason')}: $reason',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 28),
              OutlinedButton.icon(
                onPressed: () => FirebaseAuth.instance.signOut(),
                icon: const Icon(Icons.logout_rounded),
                label: Text(context.tr('Log out')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FinishProfile extends StatelessWidget {
  const _FinishProfile();

  static const Color _blue = Color(0xFF29B6F6);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Icon(Icons.badge_outlined, size: 64, color: _blue),
              const SizedBox(height: 18),
              Text(
                context.tr('Finish your profile'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text(
                context.tr(
                  'Some of your profile details are missing. Add your full name, faculty, hobbies and favourite quote so they show on your profile and posts.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, height: 1.4),
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const EditProfileScreen(),
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: _blue,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.edit_rounded),
                label: Text(
                  context.tr('Finish my profile'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingUp extends StatelessWidget {
  const _SettingUp({required this.showMessage});

  /// Only for a brand-new account whose profile is still saving.
  final bool showMessage;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(color: Color(0xFF29B6F6)),
            if (showMessage) ...<Widget>[
              const SizedBox(height: 16),
              Text(context.tr('Setting up your account…')),
            ],
          ],
        ),
      ),
    );
  }
}

//===================================================
// THE STEPS
//===================================================

class NubifyOnboardingFlow extends StatefulWidget {
  const NubifyOnboardingFlow({
    super.key,
    required this.uid,
    required this.onFinished,
  });

  final String uid;
  final VoidCallback onFinished;

  @override
  State<NubifyOnboardingFlow> createState() => _NubifyOnboardingFlowState();
}

class _NubifyOnboardingFlowState extends State<NubifyOnboardingFlow> {
  late final Future<DeveloperProfile?> _developer = _loadDeveloper();
  bool _showFriends = false;

  // The developer's account (by its id). null when you are
  // the developer, or it cannot be read.
  Future<DeveloperProfile?> _loadDeveloper() async {
    try {
      final FirebaseFirestore db = FirebaseFirestore.instance;
      const String uid = nubifyDeveloperUid;
      if (uid == widget.uid) {
        return null;
      }
      final DocumentSnapshot<Map<String, dynamic>> user = await db
          .collection('users')
          .doc(uid)
          .get();
      if (!user.exists) {
        return null;
      }
      return DeveloperProfile.fromMap(uid, user.data()!);
    } catch (error) {
      debugPrint('Developer profile: $error');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DeveloperProfile?>(
      future: _developer,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _SettingUp(showMessage: true);
        }

        final DeveloperProfile? developer = snapshot.data;
        final int total = developer == null ? 1 : 2;

        if (developer != null && !_showFriends) {
          return FollowDeveloperStep(
            developer: developer,
            myUid: widget.uid,
            stepLabel: context.tr('Step {n} of {total}', {
              'n': 1,
              'total': total,
            }),
            onNext: () => setState(() => _showFriends = true),
          );
        }

        return UserDirectoryScreen(
          onFinished: widget.onFinished,
          // Previous: back to "Follow the developer".
          onBack: developer == null
              ? null
              : () => setState(() => _showFriends = false),
          stepLabel: total == 1
              ? null
              : context.tr('Step {n} of {total}', {'n': 2, 'total': total}),
        );
      },
    );
  }
}

//===================================================
// STEP 1: FOLLOW THE DEVELOPER
//===================================================

class DeveloperProfile {
  const DeveloperProfile({
    required this.uid,
    required this.fullName,
    required this.username,
    required this.photoUrl,
  });

  factory DeveloperProfile.fromMap(String uid, Map<String, dynamic> data) {
    return DeveloperProfile(
      uid: uid,
      fullName: (data['fullName'] ?? '').toString().trim(),
      username: (data['username'] ?? '').toString().trim(),
      photoUrl: (data['photoUrl'] ?? '').toString().trim(),
    );
  }

  final String uid;
  final String fullName;
  final String username;
  final String photoUrl;
}

class FollowDeveloperStep extends StatefulWidget {
  const FollowDeveloperStep({
    super.key,
    required this.developer,
    required this.myUid,
    required this.onNext,
    this.stepLabel,
  });

  final DeveloperProfile developer;
  final String myUid;
  final VoidCallback onNext;
  final String? stepLabel;

  @override
  State<FollowDeveloperStep> createState() => _FollowDeveloperStepState();
}

class _FollowDeveloperStepState extends State<FollowDeveloperStep> {
  static const Color _blue = Color(0xFF29B6F6);
  static const Color _gold = Color(0xFFF2B01E);

  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _me =
      FirebaseFirestore.instance.collection('users').doc(widget.myUid).snapshots();
  bool _busy = false;

  Future<void> _toggle() async {
    setState(() => _busy = true);
    try {
      await ProfileService().toggleFollow(widget.developer.uid);
    } catch (error) {
      debugPrint('Follow developer: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('Could not follow. Please try again.'))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final DeveloperProfile dev = widget.developer;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(
          widget.stepLabel ?? '',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      // The first step: Previous is greyed out; Next goes on
      // to "Find friends and connect".
      bottomNavigationBar: NubifyStepButtons(
        onPrevious: null,
        onNext: widget.onNext,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _me,
        builder: (context, snapshot) {
          final List<dynamic> following =
              snapshot.data?.data()?['following'] as List<dynamic>? ??
              const <dynamic>[];
          final bool isFollowing = following.contains(dev.uid);

          return ListView(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
            children: <Widget>[
              Text(
                context.tr('Follow the developer'),
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.7,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                context.tr(
                  'Follow the developer of the app to get the latest updates about Nubify.',
                ),
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 15,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 26),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: _gold.withValues(alpha: 0.45)),
                ),
                child: Column(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: Container(
                        width: 104,
                        height: 104,
                        color: _blue.withValues(alpha: 0.15),
                        child: dev.photoUrl.isEmpty
                            ? const Icon(Icons.person_rounded, size: 52)
                            : Image(
                                image: CachedNetworkImageProvider(dev.photoUrl),
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const Icon(Icons.person_rounded, size: 52),
                              ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            dev.fullName.isEmpty ? dev.username : dev.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.onSurface,
                              fontSize: 21,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const NubifyVerificationBadge(
                          level: NubifyBadgeLevel.gold,
                          size: 22,
                        ),
                      ],
                    ),
                    if (dev.username.isNotEmpty)
                      Text(
                        '@${dev.username}',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _gold.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Text(
                        context.tr('Founder, Developer & Super Admin of Nubify'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      // Sky blue "Follow"; black "Unfollow" once followed.
                      child: isFollowing
                          ? FilledButton.icon(
                              onPressed: _busy ? null : _toggle,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                                backgroundColor: Colors.black,
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white24),
                              ),
                              icon: const Icon(Icons.person_remove_outlined),
                              label: Text(
                                context.tr('Unfollow'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          : FilledButton.icon(
                              onPressed: _busy ? null : _toggle,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                                backgroundColor: _blue,
                                foregroundColor: Colors.white,
                              ),
                              icon: _busy
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.person_add_alt_1_rounded),
                              label: Text(
                                context.tr('Follow'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

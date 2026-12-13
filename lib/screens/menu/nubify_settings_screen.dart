import 'package:flutter/material.dart';

import '../../services/chat/chat_privacy_service.dart';
import '../../widgets/profile/delete_account_dialog.dart';
import '../chat/blocked_users_screen.dart';
import '../../widgets/menu/nubify_menu_components.dart';
import 'nubify_information_screens.dart';
import 'nubify_support_screen.dart';
import '../../l10n/nubify_text.dart';
import '../../widgets/common/app_guide.dart';

//===================================================
// NUBIFY — PREMIUM SETTINGS SCREEN
//===================================================

class NubifySettingsScreen extends StatelessWidget {
  const NubifySettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return NubifyMenuPage(
      title: context.tr('Settings'),

      subtitle: context.tr('Personalize your Nubify experience.'),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: [
          //=========================================
          // APPEARANCE
          //=========================================

          Text(
            context.tr('Appearance'),

            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: NubifyMenuColors.primaryText(context),
            ),
          ),

          const SizedBox(height: 13),

          const NubifyAppearanceSelector(),

          const SizedBox(height: 13),

          //=========================================
          // SHOW THE GUIDES AGAIN
          //=========================================
          _SettingsLink(
            label: context.tr('Show the guides again'),
            icon: Icons.tips_and_updates_outlined,
            color: nubifySky,

            onTap: () async {
              await AppGuide.resetAll();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.tr('The guides will show again on every screen and game.'))),
                );
              }
            },
          ),

          const SizedBox(height: 25),

          //=========================================
          // INFORMATION
          //=========================================
          Text(
            context.tr('Information'),

            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: NubifyMenuColors.primaryText(context),
            ),
          ),

          const SizedBox(height: 13),

          //=========================================
          // ABOUT THE APP
          //=========================================
          _SettingsLink(
            label: context.tr('About the App'),
            icon: Icons.info_outline_rounded,
            color: nubifySky,

            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const NubifyAboutAppScreen(),
                ),
              );
            },
          ),

          const SizedBox(height: 11),

          //=========================================
          // TERMS AND CONDITIONS
          //=========================================
          _SettingsLink(
            label: context.tr('Terms and Conditions'),
            icon: Icons.gavel_outlined,
            color: NubifyPalette.teal,

            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const NubifyLegalScreen(type: NubifyLegalType.terms),
                ),
              );
            },
          ),

          const SizedBox(height: 11),

          //=========================================
          // PRIVACY POLICY
          //=========================================
          _SettingsLink(
            label: context.tr('Privacy Policy'),
            icon: Icons.shield_outlined,
            color: NubifyPalette.emerald,

            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const NubifyLegalScreen(type: NubifyLegalType.privacy),
                ),
              );
            },
          ),

          const SizedBox(height: 11),

          //=========================================
          // SUPPORT
          //=========================================
          _SettingsLink(
            label: context.tr('Help and Support'),
            icon: Icons.support_agent_rounded,
            color: nubifySky,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const NubifySupportScreen(),
                ),
              );
            },
          ),

          const SizedBox(height: 25),

          //=========================================
          // ACCOUNT
          //=========================================
          Text(
            context.tr('Account'),

            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: NubifyMenuColors.primaryText(context),
            ),
          ),

          const SizedBox(height: 13),

          //=========================================
          // CHAT PRIVACY
          //
          // The same switch as Chat → Chat privacy:
          // read receipts and online / last seen.
          //=========================================
          const _ChatPrivacySwitch(),

          const SizedBox(height: 11),

          //=========================================
          // BLOCKED USERS
          //
          // The same list as Chat → Blocked users:
          // everyone blocked from a profile, post,
          // NUBuzz or chat. Unblock from here.
          //=========================================
          _SettingsLink(
            label: context.tr('Blocked users'),
            icon: Icons.block_rounded,
            color: NubifyPalette.slate,

            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => BlockedUsersScreen()),
              );
            },
          ),

          const SizedBox(height: 11),

          //=========================================
          // DELETE ACCOUNT
          //=========================================
          _SettingsLink(
            label: context.tr('Delete Account'),
            icon: Icons.delete_forever_outlined,
            color: NubifyPalette.crimson,

            onTap: () {
              confirmDeleteAccount(context);
            },
          ),
        ],
      ),
    );
  }
}

//===================================================
// CHAT PRIVACY SWITCH
//
// Off: nobody sees your read receipts or when you are
// online / last seen, and you do not see theirs (the
// same rule as in Chat).
//===================================================

class _ChatPrivacySwitch extends StatefulWidget {
  const _ChatPrivacySwitch();

  @override
  State<_ChatPrivacySwitch> createState() => _ChatPrivacySwitchState();
}

class _ChatPrivacySwitchState extends State<_ChatPrivacySwitch> {
  ChatPrivacyService? _privacy;
  Stream<bool> _stream = const Stream<bool>.empty();
  bool? _pending;

  @override
  void initState() {
    super.initState();
    // Never throw while the screen is being built: a widget
    // that fails here breaks the page (Flutter's red screen).
    try {
      final ChatPrivacyService privacy = ChatPrivacyService();
      _stream = privacy.ownReadReceiptsStream();
      _privacy = privacy;
    } catch (error) {
      debugPrint('Chat privacy setting unavailable: $error');
    }
  }

  Future<void> _set(bool value) async {
    final ChatPrivacyService? privacy = _privacy;
    if (privacy == null) return;
    setState(() => _pending = value);
    try {
      await privacy.setReadReceiptsEnabled(value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('Could not save. Check your connection and try again.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: _stream,
      builder: (BuildContext context, AsyncSnapshot<bool> snapshot) {
        final bool on = _pending ?? snapshot.data ?? true;
        return Material(
          color: NubifyMenuColors.surface(context),
          borderRadius: BorderRadius.circular(19),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 6, 10),
            child: Row(
              children: <Widget>[
                const NubifyIconTile(icon: Icons.visibility_outlined, color: nubifySky),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        context.tr('Read receipts and online status'),
                        style: TextStyle(
                          color: NubifyMenuColors.primaryText(context),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        on
                            ? context.tr('On: people in chat can see when you read messages and when you are online.')
                            : context.tr('Off: nobody sees your read receipts or online status, and you do not see theirs.'),
                        style: TextStyle(
                          color: NubifyMenuColors.secondaryText(context),
                          fontSize: 12.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: on,
                  onChanged: snapshot.hasData || _pending != null ? _set : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

//===================================================
// SETTINGS ROW
//===================================================

class _SettingsLink extends StatelessWidget {
  const _SettingsLink({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: NubifyMenuColors.surface(context),

      borderRadius: BorderRadius.circular(19),

      child: InkWell(
        onTap: onTap,

        borderRadius: BorderRadius.circular(19),

        child: Padding(
          padding: const EdgeInsets.all(13),

          child: Row(
            children: [
              NubifyIconTile(icon: icon, color: color),

              const SizedBox(width: 13),

              Expanded(
                child: Text(
                  label,

                  style: TextStyle(
                    color: NubifyMenuColors.primaryText(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),

              Icon(
                Icons.chevron_right_rounded,
                color: NubifyMenuColors.secondaryText(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

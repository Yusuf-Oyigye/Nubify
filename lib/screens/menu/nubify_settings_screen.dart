import 'package:flutter/material.dart';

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

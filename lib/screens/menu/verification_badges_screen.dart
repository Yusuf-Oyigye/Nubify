import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../l10n/nubify_text.dart';
import '../../widgets/menu/nubify_menu_components.dart';
import '../../widgets/menu/faculty_avatar_guide.dart';
import 'verification_request_screen.dart';

//===================================================
// VERIFICATION BADGES
//
// What each badge colour means:
// - Gold: founder, developer and super admins.
// - Green: Honorary Recognition members and the
//   app's officials.
// - Blue: the most active members, picked by the
//   admins every month.
// Then each faculty's avatar colour, with the male,
// female and hijab avatars.
//===================================================

class VerificationBadgesScreen extends StatelessWidget {
  const VerificationBadgesScreen({super.key});

  static const Color gold = Color(0xFFF2B01E);
  static const Color green = Color(0xFF22C55E);
  static const Color blue = Color(0xFF1D9BF0);

  @override
  Widget build(BuildContext context) {
    return NubifyMenuPage(
      title: context.tr('Verification Badges'),
      subtitle: context.tr('Badges show who is official and trusted on Nubify.'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          //=========================================
          // HOW TRUST WORKS
          //=========================================
          _Card(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const NubifyIconTile(
                  icon: Symbols.verified_user_rounded,
                  color: nubifySky,
                  fill: 1,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        context.tr('How trust works on Nubify'),
                        style: _titleStyle(context),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        context.tr(
                          'Verification badges help you spot official and trusted accounts quickly and keep fake accounts away.',
                        ),
                        style: _bodyStyle(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          //=========================================
          // THE THREE BADGES
          //=========================================
          Text(
            context.tr('Verification Badges'),
            style: TextStyle(
              color: NubifyMenuColors.primaryText(context),
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.tr('Each colour tells you why an account is verified.'),
            style: _bodyStyle(context),
          ),
          const SizedBox(height: 14),

          _BadgeCard(
            color: gold,
            title: context.tr('Gold Verified'),
            who: context.tr('Founder/Developer/Super-Admin'),
            description: context.tr(
              "Reserved for Nubify's founder, developer and super admin. It confirms the account belongs to the person who build and run Nubify.",
            ),
          ),
          const SizedBox(height: 12),
          _BadgeCard(
            color: green,
            title: context.tr('Green Verified'),
            who: context.tr('Officials'),
            description: context.tr(
              "For members of Nubify's Honorary Recognition list and the app's officials, so everyone knows who is officially recognised.",
            ),
          ),
          const SizedBox(height: 12),
          _BadgeCard(
            color: blue,
            title: context.tr('Blue Verified'),
            who: context.tr('Active users'),
            description: context.tr(
              "For Nubify's most active users. Every month, the Nubify admin pick the most active users on the app and give them the blue badge.",
            ),
          ),

          //=========================================
          // APPLY FOR THE BLUE BADGE
          //=========================================
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF29B6F6),
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const VerificationRequestScreen()),
            ),
            icon: const Icon(Icons.verified_rounded),
            label: Text(context.tr('Apply for the Blue badge')),
          ),

          const SizedBox(height: 28),

          //=========================================
          // PROFILE PICTURE COLOURS BY FACULTY
          //=========================================
          const FacultyAvatarGuide(),
        ],
      ),
    );
  }
}

TextStyle _titleStyle(BuildContext context) => TextStyle(
  color: NubifyMenuColors.primaryText(context),
  fontSize: 16,
  fontWeight: FontWeight.w800,
);

TextStyle _bodyStyle(BuildContext context) => TextStyle(
  color: NubifyMenuColors.secondaryText(context),
  fontSize: 14,
  height: 1.45,
);

//===================================================
// ROUNDED CARD
//===================================================

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NubifyMenuColors.surface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: NubifyMenuColors.stroke(context)),
      ),
      child: child,
    );
  }
}

//===================================================
// ONE BADGE: icon, name, who gets it, why
//===================================================

class _BadgeCard extends StatelessWidget {
  const _BadgeCard({
    required this.color,
    required this.title,
    required this.who,
    required this.description,
  });

  final Color color;
  final String title;
  final String who;
  final String description;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Symbols.verified_rounded, fill: 1, color: color, size: 30),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: _titleStyle(context))),
              const SizedBox(width: 8),
              // Right side, like a tag; long words wrap inside it.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: NubifyMenuColors.tint(context, color),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: color.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    who,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: NubifyMenuColors.primaryText(context),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 40),
            child: Text(description, style: _bodyStyle(context)),
          ),
        ],
      ),
    );
  }
}

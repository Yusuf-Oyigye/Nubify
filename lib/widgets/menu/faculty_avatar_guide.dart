import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../utils/faculties/faculty_catalog.dart';
import '../profile/nubify_avatar.dart';
import 'nubify_menu_components.dart';

//===================================================
// PROFILE PICTURE COLOURS (VERIFICATION BADGES)
//
// Until someone adds a photo, their profile picture is
// a Nubify avatar in their faculty's colour. This shows
// each faculty's colour with the male, female (hair) and
// female (hijab) avatars, so anyone can tell a person's
// faculty from their picture.
//===================================================

class FacultyAvatarGuide extends StatelessWidget {
  const FacultyAvatarGuide({super.key});

  /// What each avatar colour is called (by faculty id).
  /// (The same colours as the faculty icons.)
  static const Map<String, String> colourNames = <String, String>{
    'medicine': 'Red',
    'oral_dental_medicine': 'Turquoise',
    'pharmacy': 'Green',
    'engineering': 'Orange',
    'computer_science': 'Blue',
    'business_administration': 'Gold',
    'mass_communication_languages': 'Magenta',
    'physical_therapy': 'Teal',
    'fine_arts': 'Purple',
    'nursing': 'Pink',
    'other': 'Blue grey',
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          context.tr('Profile picture colours'),
          style: TextStyle(
            color: NubifyMenuColors.primaryText(context),
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          context.tr(
            "Until you add a photo, your profile picture is a Nubify avatar in your faculty's colour: male, female with hair, or female with a hijab. The colour tells everyone which faculty you belong to.",
          ),
          style: TextStyle(
            color: NubifyMenuColors.secondaryText(context),
            fontSize: 14,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 14),
        for (final NubifyFaculty faculty in NubifyFacultyCatalog.all) ...<Widget>[
          _FacultyAvatarCard(faculty: faculty),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _FacultyAvatarCard extends StatelessWidget {
  const _FacultyAvatarCard({required this.faculty});

  final NubifyFaculty faculty;

  @override
  Widget build(BuildContext context) {
    final Color colour = NubifyAvatarColors.forFaculty(faculty.id);
    final String colourName =
        FacultyAvatarGuide.colourNames[faculty.id] ?? '';

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: NubifyMenuColors.surface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colour.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          //=========================================
          // FACULTY + ITS COLOUR
          //=========================================
          Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colour,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(faculty.icon, color: Colors.white, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Text(
                  context.tr(faculty.name),
                  style: TextStyle(
                    color: NubifyMenuColors.primaryText(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                  ),
                ),
              ),
              if (colourName.isNotEmpty) ...<Widget>[
                const SizedBox(width: 8),
                // Shrinks (and wraps) on small phones and long words.
                Flexible(
                  flex: 2,
                  child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: NubifyMenuColors.tint(context, colour),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: colour.withValues(alpha: 0.55)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          context.tr(colourName),
                          style: TextStyle(
                            color: NubifyMenuColors.primaryText(context),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 14),

          //=========================================
          // THE THREE AVATARS IN THAT COLOUR
          //=========================================
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              _avatar(context, NubifyAvatarStyle.male, context.tr('Male')),
              _avatar(context, NubifyAvatarStyle.female, context.tr('Female')),
              _avatar(context, NubifyAvatarStyle.hijab, context.tr('Hijab')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _avatar(BuildContext context, String style, String label) {
    return Column(
      children: <Widget>[
        NubifyAvatar(style: style, faculty: faculty.id, size: 62),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            color: NubifyMenuColors.secondaryText(context),
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

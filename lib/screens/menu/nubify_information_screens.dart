import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/menu/nubify_menu_components.dart';
import '../../widgets/common/translatable_text.dart';
import '../../l10n/nubify_text.dart';

//===================================================
// NUBIFY — ABOUT THE APP
//
// Laid out like The University: the logo at the top,
// then one written piece about Nubify.
//===================================================

class NubifyAboutAppScreen extends StatelessWidget {
  const NubifyAboutAppScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return NubifyMenuPage(
      title: context.tr('About the App'),

      subtitle:
          context.tr('Nubify · Campus Social\nBuilt for the Nahda University student community.'),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: [
          //=========================================
          // NUBIFY LOGO
          //=========================================
          Container(
            padding: const EdgeInsets.all(24),

            decoration: BoxDecoration(
              color: const Color(0xFF103A75),
              borderRadius: BorderRadius.circular(25),
            ),

            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image.asset(
                  'assets/images/nubify_about_logo.jpg',
                  height: 230,
                  fit: BoxFit.contain,
                  semanticLabel: 'Nubify · Campus Social · Powered by Digitaldoc',
                ),
              ),
            ),
          ),

          const SizedBox(height: 14),

          //=========================================
          // ABOUT NUBIFY
          //=========================================
          const _AboutNubifyPanel(),

          const SizedBox(height: 16),

          //=========================================
          // CREDITS (required by the CC-BY 4.0 licence)
          //=========================================
          Text(context.tr('Marketplace cart icon: Twemoji by Twitter, Inc. and other '
            'contributors, licensed under CC-BY 4.0.'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: NubifyMenuColors.secondaryText(context),
            ),
          ),
        ],
      ),
    );
  }
}

//===================================================
// THE WRITE-UP
//
// The first paragraph explains the name, with "NUB" and
// -ify in bold (and in English) in every language: its
// translations keep {nub} and {ify}.
//===================================================

const String _aboutNameText =
    'Nubify comes from {nub}, which means Nahda University Beni-Suef, and {ify}, a suffix in English which means "to make", "to turn into" or "to cause something to become". So Nubify can simply be interpreted as making NUB digital: bringing NUB students together digitally.';

const String _aboutAppText =
    'Nubify is the campus social app built for the students of Nahda University. It brings the people, conversations and everyday life of the university together in one place, so that every student can stay close to campus and find their community.\n\n'
    "At the heart of Nubify is the Home feed, where students share posts with photos, videos and polls, react and comment, repost or quote what others have shared, and tag friends using their @username. Any post can be translated into the reader's own language with a single tap.\n\n"
    'Stories capture the moments of each day as photos, videos, text or polls. They disappear after 24 hours, and the best ones can be kept as highlights on a profile. NUBuzz brings short videos from campus life, made to be watched, enjoyed and shared.\n\n'
    'Messages and groups keep classmates and friends connected, whether in a private conversation or in a group for a class, a faculty or a team. NUB Huddles adds live audio rooms, where anyone can start a conversation or join one and raise a hand to speak.\n\n'
    'The NUB Marketplace lets students buy and sell on campus, from textbooks and gadgets to food and services, dealing directly with one another. NUBi is an AI study partner that answers questions, explains lessons and tests understanding through MindRush quizzes, while the Egyptian Arabic course teaches the language people speak every day through short lessons and smart reviews.\n\n'
    'When it is time to relax, the Game Hub offers Pool, Ludo, Whot!, Chess, Draughts and X & O, with leaderboards ranked by wins. The NUB Map shows the campus by satellite, with its faculties and places marked and walking directions to each of them.\n\n'
    'Students can find friends and follow people from every faculty, explore photos of the campus, discover each faculty and its programmes, and read the story of Nahda University. Verification badges show who is verified, and Honorary Recognition thanks those who helped build Nubify.\n\n'
    'Nubify is available in English, Arabic, French, Hausa, Yoruba and Hindi, and it is designed to keep everyone safe: any account can be blocked or reported at any time, and every report is reviewed in confidence.\n\n'
    'Nubify is more than an app. It is the digital home of NUB: one campus, more connections.';

class _AboutNubifyPanel extends StatelessWidget {
  const _AboutNubifyPanel();

  List<InlineSpan> _withBold(String text) {
    const TextStyle bold = TextStyle(fontWeight: FontWeight.w900);
    final List<InlineSpan> spans = <InlineSpan>[];
    final RegExp marks = RegExp(r'\{(nub|ify)\}');
    int start = 0;
    for (final RegExpMatch match in marks.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      spans.add(
        TextSpan(text: match.group(1) == 'nub' ? '"NUB"' : '-ify', style: bold),
      );
      start = match.end;
    }
    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start)));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle body = TextStyle(
      fontSize: 14.5,
      height: 1.7,
      color: NubifyMenuColors.primaryText(context),
    );

    return Container(
      padding: const EdgeInsets.all(21),

      decoration: BoxDecoration(
        color: NubifyMenuColors.surface(context),
        border: Border.all(color: NubifyMenuColors.stroke(context)),
        borderRadius: BorderRadius.circular(22),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(
            context.tr('About Nubify'),
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: NubifyMenuColors.primaryText(context),
            ),
          ),

          const SizedBox(height: 14),

          SelectableText.rich(
            TextSpan(children: _withBold(context.tr(_aboutNameText))),
            style: body,
          ),

          const SizedBox(height: 14),

          SelectableText(context.tr(_aboutAppText), style: body),
        ],
      ),
    );
  }
}

//===================================================
// NUBIFY — ABOUT THE DEVELOPER
//===================================================

class NubifyDeveloperScreen extends StatelessWidget {
  const NubifyDeveloperScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return NubifyMenuPage(
      title: context.tr('About the Developer'),
      subtitle: context.tr('Meet the person behind the Nubify experience.'),

      child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('nubify_public_pages')
            .doc('developer')
            .snapshots(),

        builder: (context, snapshot) {
          //=========================================
          // ERROR
          //=========================================

          if (snapshot.hasError) {
            return _EmptyPublishedPage(
              icon: Icons.wifi_off_rounded,
              title: context.tr('Developer profile unavailable'),
              message:
                  context.tr('Unable to load the developer information. Please try again.'),
            );
          }

          //=========================================
          // LOADING
          //=========================================

          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final data = snapshot.data?.data();

          //=========================================
          // NO PUBLISHED DEVELOPER PROFILE
          //=========================================

          if (data == null ||
              data['published'] != true ||
              (data['name'] ?? '').toString().trim().isEmpty) {
            return _EmptyPublishedPage(
              icon: Icons.person_outline_rounded,
              title: context.tr('Developer details coming soon'),
              message:
                  context.tr('The verified developer biography has not been published yet.'),
            );
          }

          //=========================================
          // FIRESTORE DATA
          //=========================================

          final name = data['name'].toString().trim();

          final role = (data['role'] ?? 'Developer').toString();

          final photo = (data['photoUrl'] ?? '').toString();

          final biography = (data['biography'] ?? '').toString();

          final vision = (data['vision'] ?? '').toString();

          final thanks = (data['appreciation'] ?? '').toString();

          final links = data['links'] is Map
              ? Map<String, dynamic>.from(data['links'] as Map)
              : <String, dynamic>{};

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,

            children: [
              //=====================================
              // DEVELOPER PROFILE CARD
              //=====================================

              Container(
                padding: const EdgeInsets.all(26),

                decoration: BoxDecoration(
                  color: NubifyMenuColors.surface(context),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: NubifyMenuColors.stroke(context)),
                ),

                child: Column(
                  children: [
                    CircleAvatar(
                      backgroundColor: NubifyMenuColors.tint(
                        context,
                        NubifyPalette.violet,
                      ),
                      radius: 45,

                      backgroundImage: photo.isNotEmpty
                          ? NetworkImage(photo)
                          : null,

                      child: photo.isEmpty
                          ? const Icon(
                              Icons.person_rounded,
                              color: NubifyPalette.violet,
                              size: 43,
                            )
                          : null,
                    ),

                    const SizedBox(height: 16),

                    Text(
                      name,
                      textAlign: TextAlign.center,

                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                        color: NubifyMenuColors.primaryText(context),
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      role,
                      style: const TextStyle(
                        color: NubifyPalette.violet,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),

              //=====================================
              // BIOGRAPHY
              //=====================================
              if (biography.trim().isNotEmpty) ...[
                const SizedBox(height: 14),

                _TextPanel(title: context.tr('Biography'), content: biography),
              ],

              //=====================================
              // VISION
              //=====================================
              if (vision.trim().isNotEmpty) ...[
                const SizedBox(height: 14),

                _TextPanel(title: context.tr('Vision'), content: vision),
              ],

              //=====================================
              // COMMUNITY APPRECIATION
              //=====================================
              if (thanks.trim().isNotEmpty) ...[
                const SizedBox(height: 14),

                _TextPanel(title: context.tr('To the Nubify community'), content: thanks),
              ],

              //=====================================
              // DEVELOPER LINKS
              //=====================================
              if (links.isNotEmpty) ...[
                const SizedBox(height: 14),

                ...links.entries
                    .where((e) => e.value.toString().trim().isNotEmpty)
                    .map(
                      (e) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),

                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.link_rounded),

                          label: Text('Copy ${e.key} link'),

                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: e.value.toString()),
                            );

                            if (!context.mounted) {
                              return;
                            }

                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(context.tr('Link copied'))),
                            );
                          },
                        ),
                      ),
                    ),
              ],
            ],
          );
        },
      ),
    );
  }
}

//===================================================
// LEGAL DOCUMENT TYPES
//===================================================

enum NubifyLegalType { terms, privacy }

//===================================================
// NUBIFY — TERMS AND PRIVACY POLICY
//===================================================

class NubifyLegalScreen extends StatelessWidget {
  const NubifyLegalScreen({super.key, required this.type});

  final NubifyLegalType type;

  @override
  Widget build(BuildContext context) {
    final isTerms = type == NubifyLegalType.terms;

    final title = isTerms ? 'Terms and Conditions' : 'Privacy Policy';

    // The owner can publish a translation next to the
    // English (body_ar, title_ar ...); otherwise readers
    // get the English with a Translate link.
    final String language = Localizations.localeOf(context).languageCode;

    return NubifyMenuPage(
      title: context.tr(title),

      subtitle: isTerms
          ? context.tr('The official Nubify terms, when published.')
          : context.tr('The official Nubify privacy policy, when published.'),

      child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('nubify_public_pages')
            .doc(isTerms ? 'terms' : 'privacy')
            .snapshots(),

        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _EmptyPublishedPage(
              icon: Icons.wifi_off_rounded,
              title: context.tr('Document unavailable'),
              message:
                  context.tr('We could not load this page right now. Please retry later.'),
            );
          }

          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final data = snapshot.data?.data();

          final String translated =
              (data?['body_$language'] ?? '').toString().trim();

          final text = translated.isNotEmpty
              ? translated
              : (data?['body'] ?? '').toString().trim();

          if (data?['published'] != true || text.isEmpty) {
            return _EmptyPublishedPage(
              icon: isTerms ? Icons.gavel_rounded : Icons.shield_outlined,

              title: context.tr('Official document not yet published'),

              message: context.tr(
                'No approved {title} is configured. Do not treat this as a legal policy.',
                {'title': context.tr(title)},
              ),
            );
          }

          return _TextPanel(
            title: (data?['title_$language'] ??
                    data?['title'] ??
                    context.tr(title))
                .toString(),

            content: text,

            translatable: translated.isEmpty,
          );
        },
      ),
    );
  }
}
//===================================================
// NUB — THE UNIVERSITY
//===================================================

class NubUniversityScreen extends StatelessWidget {
  const NubUniversityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return NubifyMenuPage(
      title: context.tr('The University'),
      subtitle: context.tr('Nahda University in Beni Suef · Est. 2006'),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: [
          //=========================================
          // UNIVERSITY LOGO
          //=========================================
          Container(
            padding: const EdgeInsets.all(24),

            decoration: BoxDecoration(
              color: const Color(0xFF103A75),
              borderRadius: BorderRadius.circular(25),
            ),

            child: Image.asset(
              'assets/images/nub_logo.png',
              height: 200,
              fit: BoxFit.contain,
            ),
          ),

          const SizedBox(height: 14),

          //=========================================
          // ABOUT THE UNIVERSITY
          //=========================================
          _TextPanel(
            title: context.tr('About Nahda University'),
            content: context.tr(_nubAboutText),
          ),

        ],
      ),
    );
  }
}

const _nubAboutText = '''Nahda University in Beni Suef (NUB) is a leading private Egyptian university established in 2006 and located in New Beni Suef, Beni Suef Governorate, Egypt. As one of the pioneers of private higher education in Upper Egypt, the university is dedicated to providing quality education, advancing scientific research, encouraging innovation, and preparing students to become competent professionals and future leaders.

The university comprises ten faculties: Medicine, Oral and Dental Medicine, Pharmacy, Physical Therapy, Nursing, Engineering, Computer Science, Business Administration, Mass Communication and Applied Languages, and Fine Arts. Through its diverse academic programmes, NUB provides students with opportunities to pursue their educational and professional ambitions across various disciplines.

Nahda University emphasizes academic excellence, practical learning, critical thinking, research, entrepreneurship, and community engagement. Its educational environment combines theoretical knowledge with practical and professional training, supported by laboratories, libraries, digital learning resources, specialized facilities, and clinical training opportunities through its university hospital.

The university also promotes international academic collaboration, faculty development, scientific conferences, student activities, and professional development opportunities to broaden students' academic and cultural experiences.

Beyond the classroom, NUB encourages students to participate in extracurricular activities, sports, cultural events, scientific initiatives, and community service. It aims to create an inclusive and supportive university environment where students can develop their knowledge, talents, leadership abilities, creativity, and interpersonal skills.

With its commitment to education, research, innovation, and societal development, Nahda University continues to contribute to the advancement of higher education in Egypt, particularly in Upper Egypt, while preparing graduates to meet the challenges and opportunities of an increasingly connected world.''';

//===================================================
// REUSABLE TEXT CONTENT PANEL
//===================================================

class _TextPanel extends StatelessWidget {
  const _TextPanel({
    required this.title,
    required this.content,
    this.translatable = false,
  });

  final String title;
  final String content;

  // Shows the Translate link under the text (published
  // documents only in English).
  final bool translatable;

  TextStyle _contentStyle(BuildContext context) => TextStyle(
    fontSize: 14.5,
    height: 1.7,
    color: NubifyMenuColors.primaryText(context),
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(21),

      decoration: BoxDecoration(
        color: NubifyMenuColors.surface(context),

        border: Border.all(color: NubifyMenuColors.stroke(context)),

        borderRadius: BorderRadius.circular(22),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(
            title,

            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: NubifyMenuColors.primaryText(context),
            ),
          ),

          const SizedBox(height: 14),

          if (translatable)
            TranslatableText(
              text: content,
              builder: (String shown) =>
                  SelectableText(shown, style: _contentStyle(context)),
            )
          else
            SelectableText(content, style: _contentStyle(context)),
        ],
      ),
    );
  }
}

//===================================================
// EMPTY OR UNPUBLISHED CONTENT STATE
//===================================================

class _EmptyPublishedPage extends StatelessWidget {
  const _EmptyPublishedPage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 38),

      child: Column(
        children: [
          Icon(icon, color: NubifyPalette.slate, size: 47),

          const SizedBox(height: 18),

          Text(
            title,
            textAlign: TextAlign.center,

            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: NubifyMenuColors.primaryText(context),
            ),
          ),

          const SizedBox(height: 9),

          Text(
            message,
            textAlign: TextAlign.center,

            style: TextStyle(
              color: NubifyMenuColors.secondaryText(context),
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

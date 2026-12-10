import 'package:flutter/material.dart';

//===================================================
// NUBIFY PRIVACY POLICY AND TERMS AND CONDITIONS
//
// Written for Nubify as it works today. Each section's
// text uses blank lines between paragraphs and "• " at
// the start of a list item. Titles and labels are
// translated with the app; the section text has a
// Translate button.
//===================================================

class LegalSection {
  const LegalSection({
    required this.title,
    required this.icon,
    required this.body,
  });

  final String title;
  final IconData icon;
  final String body;
}

class LegalDocument {
  const LegalDocument({
    required this.title,
    required this.icon,
    required this.color,
    required this.intro,
    required this.glance,
    required this.sections,
  });

  final String title;
  final IconData icon;
  final Color color;
  final String intro;

  /// "At a glance": the most important points.
  final List<String> glance;

  final List<LegalSection> sections;
}

//===================================================
// PRIVACY POLICY
//===================================================

const LegalDocument nubifyPrivacyPolicy = LegalDocument(
  title: 'Privacy Policy',
  icon: Icons.shield_rounded,
  color: Color(0xFF2EB58A),
  intro:
      'Nubify respects your privacy and protects the information you share in the app. This Privacy Policy explains what Nubify collects, why, how it is used and protected, who can see it, and the choices you have.',
  glance: <String>[
    'Nubify never sells or rents your personal information.',
    'Your messages are private: Nubify administrators cannot read them.',
    'Your email, phone number and password never show on your profile.',
    'You can edit your profile, block, report or delete your account at any time.',
  ],
  sections: <LegalSection>[
    LegalSection(
      title: 'About Nubify',
      icon: Icons.school_rounded,
      body:
          'Nubify is the campus social app built for the students and community of Nahda University in Beni Suef (NUB), Egypt. Nubify is created and run by its founder and developer.\n\n'
          'This policy applies to the Nubify app and every feature inside it: the Home feed, Stories, NUBuzz, NUB Trend, Messages and groups, NUB Huddles, the NUB Marketplace, NUBI, the Egyptian Arabic course, the Game Hub, NUB Map, Explore NUB and the dashboard used by Nubify staff.',
    ),
    LegalSection(
      title: 'Information you give Nubify',
      icon: Icons.edit_note_rounded,
      body:
          'When you create an account and use Nubify, you give:\n\n'
          '• Account details: your email address (to sign in) and your password. Passwords are handled by Firebase Authentication; Nubify never sees or stores them in readable form.\n'
          '• An optional Egyptian mobile number, kept private and used only for Marketplace calls when you allow them.\n'
          '• Profile details: full name, username, gender and avatar style, faculty, hobbies, favourite quote, profile picture and cover photo.\n'
          '• What you share: posts, photos, videos, polls, captions, comments, replies, reactions, reposts and quotes, stories and highlights, NUBuzz videos, Marketplace listings, and everything you send in chats, groups and Huddles (text, voice notes, pictures, videos and files).\n'
          '• What you ask NUBI: questions, notes and files you send to NUBI and MindRush.\n'
          '• Reports and messages you send through Help and Support.',
    ),
    LegalSection(
      title: 'Information collected as you use Nubify',
      icon: Icons.insights_rounded,
      body:
          '• Activity: likes and reactions, follows, saves, post and story views, games played and their results, and Egyptian Arabic progress and reviews.\n'
          '• Device information: a notification token (to send you push notifications), your language and appearance settings, and the basic technical details Nubify needs to work properly, such as your app version and error reports.\n'
          '• Location: only when you open NUB Map and allow it, your phone uses its location to show where you are on the map. Nubify does not save your location. Walking directions open in Google Maps.',
    ),
    LegalSection(
      title: 'How Nubify uses your information',
      icon: Icons.tune_rounded,
      body:
          '• To create and secure your account.\n'
          '• To run every feature: show your profile and posts, deliver messages, calls and notifications, run Huddles, games, NUBI and the Egyptian Arabic course.\n'
          '• To arrange what you see: the feed, the order of stories, people to follow and NUB Trend.\n'
          '• To keep Nubify safe: review reports, remove harmful content, stop spam, scams and impersonation, and enforce the Terms and Conditions.\n'
          '• To answer you when you contact Help and Support.\n'
          '• To meet legal obligations.',
    ),
    LegalSection(
      title: 'What other people can see',
      icon: Icons.visibility_rounded,
      body:
          '• Your profile: full name, username, picture, cover, faculty, hobbies, favourite quote and verification badge.\n'
          '• What you post: posts, comments, replies, NUBuzz videos and Marketplace listings are visible to Nubify users. Stories are visible to Nubify users and disappear from the story tray after 24 hours.\n'
          '• Games: your name, wins and leaderboard results.\n'
          '• Messages are visible only to the people in the conversation. Nubify administrators cannot read them; the dashboard only shows total numbers of messages.\n'
          '• Your email, phone number and password are never shown on your profile.',
    ),
    LegalSection(
      title: 'How Nubify protects your information',
      icon: Icons.lock_rounded,
      body:
          '• Information travels between your phone and Nubify\'s servers encrypted.\n'
          '• Database rules control exactly who can read or change each piece of information.\n'
          '• Sensitive actions, such as changing account status or badges, are only done on Nubify\'s servers, after checking permissions, and every one is recorded.\n'
          '• Staff access is limited to their role and can be removed at any time.\n\n'
          'No system is perfectly secure. Please use a strong password, keep it secret and tell Nubify at once through Help and Support if you think your account has been used by someone else.',
    ),
    LegalSection(
      title: 'How long Nubify keeps information',
      icon: Icons.history_rounded,
      body:
          '• Your account information is kept while your account exists.\n'
          '• Stories leave the story tray after 24 hours; they stay in your private Story Archive and highlights until you delete them.\n'
          '• Content you delete is removed from Nubify. Copies may remain in backups for a limited time.\n'
          '• Reports, moderation decisions and staff records are kept as long as needed to keep the community safe and to meet legal obligations.\n'
          '• When you delete your account, your profile and content are removed. Copies other people already have, such as messages you sent them, may remain in their conversations.',
    ),
    LegalSection(
      title: 'Your choices and rights',
      icon: Icons.verified_user_rounded,
      body:
          '• Edit your profile at any time.\n'
          '• Choose your chat privacy, such as who sees when you are online, in Chats under Chat privacy.\n'
          '• Block or report any account, post, comment or listing.\n'
          '• Delete your posts, comments, stories, listings and messages.\n'
          '• Delete your account from Settings.\n'
          '• Turn off camera, microphone, photos, location or notifications at any time in your phone\'s settings.',
    ),
    LegalSection(
      title: 'NUBI and other smart features',
      icon: Icons.auto_awesome_rounded,
      body:
          '• NUBI\'s answers are written by artificial intelligence and can be wrong. Check important information.\n'
          '• What you send to NUBI is processed by an artificial intelligence service to produce the answer. Do not send passwords, health records or other private information about yourself or anyone else.\n'
          '• Translations are made on your phone by Google ML Kit; the text you translate is not sent to Nubify.',
    ),
    LegalSection(
      title: 'Verification badges',
      icon: Icons.workspace_premium_rounded,
      body:
          'A badge shows beside a person\'s name across Nubify. Gold is reserved for Nubify\'s founder, developer and Super Admin. Green is for Nubify officials and members of the Honorary Recognition list. Blue is given by the Nubify admin to the most active users. Badges are based on information Nubify already has, such as roles and activity.',
    ),
    LegalSection(
      title: 'Changes to this policy',
      icon: Icons.update_rounded,
      body:
          'Nubify may update this Privacy Policy as the app grows. When a change is important, Nubify will tell you in the app. If you keep using Nubify after a change, the updated policy applies.',
    ),
    LegalSection(
      title: 'Contact Nubify',
      icon: Icons.support_agent_rounded,
      body:
          'For any question about your privacy or this policy, or to make a request, open Menu, then Help and Support, and write to Nubify by WhatsApp or email. You will get an answer as soon as possible.',
    ),
  ],
);

//===================================================
// TERMS AND CONDITIONS
//===================================================

const LegalDocument nubifyTermsAndConditions = LegalDocument(
  title: 'Terms and Conditions',
  icon: Icons.gavel_rounded,
  color: Color(0xFF397FD4),
  intro:
      'Welcome to Nubify. These Terms and Conditions are the rules for using Nubify. By creating an account or using the app, you agree to them. If you do not agree, please do not use Nubify.',
  glance: <String>[
    'Nubify is for the NUB community: one real person, one account.',
    'Be respectful. Harassment, hate, nudity, scams and impersonation are not allowed.',
    'You own what you post; you are responsible for it too.',
    'Marketplace deals are between students. Nubify does not handle payments.',
  ],
  sections: <LegalSection>[
    LegalSection(
      title: 'About Nubify',
      icon: Icons.school_rounded,
      body:
          'Nubify is the campus social app built for the students and community of Nahda University in Beni Suef (NUB), Egypt. It is created and run by its founder and developer.\n\n'
          'Nubify is an independent app made for the NUB community. Unless Nahda University announces otherwise, Nubify is not an official university service, and nothing in the app is an official statement of the university.',
    ),
    LegalSection(
      title: 'Who can use Nubify',
      icon: Icons.how_to_reg_rounded,
      body:
          '• Nubify is for students and members of the Nahda University community.\n'
          '• Give true information. Use your real name and your own picture or the Nubify avatar.\n'
          '• One person, one account. Do not create accounts for someone else, share your account or sell it.',
    ),
    LegalSection(
      title: 'Your account',
      icon: Icons.manage_accounts_rounded,
      body:
          '• Keep your password secret. You are responsible for what happens on your account.\n'
          '• Tell Nubify at once through Help and Support if you think someone else has used your account.\n'
          '• Usernames must follow Nubify\'s username rules. Nubify may change a username that pretends to be someone else or breaks these terms.',
    ),
    LegalSection(
      title: 'Community rules',
      icon: Icons.diversity_3_rounded,
      body:
          'Nubify is a place for everyone at NUB. You must not post, send or share anything that:\n\n'
          '• harasses, bullies, threatens or shames anyone;\n'
          '• attacks people for their religion, nationality, ethnicity, gender, disability or any other part of who they are;\n'
          '• contains nudity, sexual content or graphic violence;\n'
          '• pretends to be another person, a faculty, the university or Nubify staff, or copies a verification badge;\n'
          '• is spam, a scam, a chain message or misleading on purpose;\n'
          '• shares other people\'s private information, pictures or messages without their permission;\n'
          '• breaks the law or encourages others to break it;\n'
          '• copies other people\'s work without permission.',
    ),
    LegalSection(
      title: 'Your content',
      icon: Icons.photo_library_rounded,
      body:
          '• You own what you post. You are responsible for it and must have the right to share it.\n'
          '• By posting, you allow Nubify to store, show and share your content inside the app, and to make the copies needed to run Nubify (for example resizing a picture or translating a caption). This permission ends when you delete the content or your account, except for copies others already have.\n'
          '• Nubify may remove content that breaks these terms or the law.',
    ),
    LegalSection(
      title: 'Messages, calls and Huddles',
      icon: Icons.forum_rounded,
      body:
          '• Conversations are private to the people in them. Do not record calls or Huddles, or share screenshots of private chats, without the consent of the people involved.\n'
          '• Huddle hosts and co-hosts can manage speakers and remove people who break the rules.\n'
          '• You can block anyone at any time.',
    ),
    LegalSection(
      title: 'NUB Marketplace',
      icon: Icons.storefront_rounded,
      body:
          '• Students buy and sell directly with each other. Nubify is not a buyer, seller or delivery service, does not handle payments and does not guarantee any item or service.\n'
          '• Describe items honestly, with real pictures and fair prices.\n'
          '• Do not sell weapons, drugs, alcohol, tobacco, medicines that need a prescription, stolen or fake goods, exam papers or answers, accounts, or anything illegal.\n'
          '• Meet in safe public places on campus, check items before paying, and report suspicious listings.\n'
          '• Nubify staff may remove listings that break these rules.',
    ),
    LegalSection(
      title: 'NUBI and learning features',
      icon: Icons.auto_awesome_rounded,
      body:
          '• NUBI, MindRush and the Egyptian Arabic course are learning aids. NUBI\'s answers are written by artificial intelligence and can be wrong, so check important information with your lecturers and official course materials.\n'
          '• NUBI is not medical, legal or professional advice.\n'
          '• Fair daily limits apply.',
    ),
    LegalSection(
      title: 'Game Hub',
      icon: Icons.sports_esports_rounded,
      body:
          '• Games are for fun. There is no betting, real money or prize.\n'
          '• Play fair. Cheating, abusing bugs or leaving games on purpose to hurt others is not allowed.\n'
          '• Leaderboards and ranks may be corrected if something goes wrong.',
    ),
    LegalSection(
      title: 'Verification badges and staff',
      icon: Icons.workspace_premium_rounded,
      body:
          '• Badges are given and removed at Nubify\'s discretion. They cannot be bought, sold, transferred or requested.\n'
          '• Gold belongs only to Nubify\'s founder, developer and Super Admin. Green is for Nubify officials and members of the Honorary Recognition list. Blue is given by the Nubify admin to the most active users.\n'
          '• Staff appointed by the Super Admin must use their access only for their role.',
    ),
    LegalSection(
      title: 'Safety and enforcement',
      icon: Icons.policy_rounded,
      body:
          'To protect the community, Nubify may, depending on how serious a problem is:\n\n'
          '• remove content or listings;\n'
          '• give a warning;\n'
          '• restrict what an account can do;\n'
          '• suspend an account for a time;\n'
          '• ban an account.\n\n'
          'If you think a decision was wrong, tell Nubify through Help and Support and the Nubify team will look at it again.',
    ),
    LegalSection(
      title: 'Nubify\'s name and app',
      icon: Icons.copyright_rounded,
      body:
          'The Nubify name, logo, designs and software belong to Nubify. Do not sell or change them.\n\n'
          'Do not try to get into parts of Nubify you are not allowed to use, collect other users\' information automatically, or overload or harm the app.',
    ),
    LegalSection(
      title: 'Other services',
      icon: Icons.link_rounded,
      body:
          'Nubify can open other services, such as Google Maps, WhatsApp, links people share and Marketplace calls. Their own terms apply, and Nubify is not responsible for them.',
    ),
    LegalSection(
      title: 'Disclaimers',
      icon: Icons.info_rounded,
      body:
          '• Nubify is provided "as is". Nubify works hard to stay running well and safe, but cannot promise it will always be available, free of errors or that all content is correct.\n'
          '• Information about the university, faculties, programmes and NUB Map is given to help you; for official information, check Nahda University\'s own sources.\n'
          '• What people post is their own opinion, not Nubify\'s.',
    ),
    LegalSection(
      title: 'Limitation of liability',
      icon: Icons.balance_rounded,
      body:
          'As far as the law allows, Nubify is not responsible for losses caused by other users, by Marketplace deals, by content people post or by things outside Nubify\'s control, such as network problems.',
    ),
    LegalSection(
      title: 'Ending your use of Nubify',
      icon: Icons.logout_rounded,
      body:
          'You can delete your account at any time from Settings. Nubify can suspend or close accounts that break these terms, or when the law requires it.',
    ),
    LegalSection(
      title: 'Changes to these terms',
      icon: Icons.update_rounded,
      body:
          'Nubify may update these terms as the app grows. When a change is important, Nubify will tell you in the app. If you keep using Nubify after a change, the updated terms apply.',
    ),
    LegalSection(
      title: 'Contact Nubify',
      icon: Icons.support_agent_rounded,
      body:
          'For any question about these terms, open Menu, then Help and Support, and write to Nubify by WhatsApp or email.',
    ),
  ],
);

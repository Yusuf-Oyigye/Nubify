import 'package:flutter/material.dart';

import '../../screens/onboarding/nubify_onboarding.dart' show nubifyDeveloperUid;

//===================================================
// NUBIFY ADMINISTRATION: PERMISSIONS, SECTIONS, ROLES
//
// What each administrator may do is a list of
// permission keys saved on their appointment
// (adminAppointments/{uid}.permissions). Firestore rules
// check the same keys, so hiding a button is never the
// only protection.
//
// Only what an administrator may SEE about a role lives
// here (title, purpose, responsibilities, permissions).
// Confidential restrictions are never part of the app:
// they live in adminRolesPrivate, which only the Super
// Admin can read.
//===================================================

/// The platform owner. Fixed: no screen can appoint
/// another Super Admin.
const String nubifySuperAdminUid = nubifyDeveloperUid;

class AdminPermission {
  const AdminPermission(this.key, this.label);

  final String key;
  final String label;
}

class AdminPermissionGroup {
  const AdminPermissionGroup(this.id, this.title, this.icon, this.permissions);

  final String id;
  final String title;
  final IconData icon;
  final List<AdminPermission> permissions;
}

abstract final class AdminPermissions {
  static const List<AdminPermissionGroup> groups = <AdminPermissionGroup>[
    AdminPermissionGroup('dashboard', 'Dashboard', Icons.space_dashboard_rounded, <AdminPermission>[
      AdminPermission('dashboard.overview', 'View overview'),
      AdminPermission('dashboard.analytics', 'View analytics'),
      AdminPermission('dashboard.analytics_detailed', 'View detailed analytics'),
      AdminPermission('dashboard.export', 'Export analytics'),
    ]),
    AdminPermissionGroup('users', 'Users', Icons.people_alt_rounded, <AdminPermission>[
      AdminPermission('users.view', 'View users'),
      AdminPermission('users.search', 'Search users'),
      AdminPermission('users.profile', 'View user profiles'),
      AdminPermission('users.edit', 'Edit authorised user information'),
      AdminPermission('users.suspend', 'Suspend users'),
      AdminPermission('users.reactivate', 'Reactivate users'),
      AdminPermission('users.ban', 'Ban users'),
    ]),
    AdminPermissionGroup('verification', 'Verification', Icons.verified_user_rounded, <AdminPermission>[
      AdminPermission('verification.view', 'View requests'),
      AdminPermission('verification.review', 'Review submitted information'),
      AdminPermission('verification.approve', 'Approve requests'),
      AdminPermission('verification.reject', 'Reject requests'),
      AdminPermission('verification.request_info', 'Request additional information'),
      AdminPermission('verification.revoke', 'Revoke verification'),
      AdminPermission('verification.configure', 'Manage verification configuration'),
    ]),
    AdminPermissionGroup('badges', 'Badges', Icons.workspace_premium_rounded, <AdminPermission>[
      AdminPermission('badges.view', 'View badge records'),
      AdminPermission('badges.blue_assign', 'Assign the Blue badge'),
      AdminPermission('badges.blue_revoke', 'Revoke the Blue badge'),
    ]),
    AdminPermissionGroup('content', 'Content', Icons.article_rounded, <AdminPermission>[
      AdminPermission('content.view', 'View content'),
      AdminPermission('content.create', 'Create content'),
      AdminPermission('content.edit', 'Edit content'),
      AdminPermission('content.publish', 'Publish content'),
      AdminPermission('content.unpublish', 'Unpublish content'),
      AdminPermission('content.delete', 'Delete content'),
      AdminPermission('content.pin', 'Pin posts'),
      AdminPermission('content.unpin', 'Unpin posts'),
      AdminPermission('honorary.manage', 'Manage Honorary Recognition'),
    ]),
    AdminPermissionGroup('moderation', 'Moderation', Icons.shield_rounded, <AdminPermission>[
      AdminPermission('moderation.view', 'View reports'),
      AdminPermission('moderation.review', 'Review reports'),
      AdminPermission('moderation.dismiss', 'Dismiss reports'),
      AdminPermission('moderation.remove', 'Remove content'),
      AdminPermission('moderation.warn', 'Issue warnings'),
      AdminPermission('moderation.restrict', 'Restrict users'),
      AdminPermission('moderation.suspend', 'Suspend users'),
      AdminPermission('moderation.ban', 'Ban users'),
      AdminPermission('moderation.escalate', 'Escalate cases'),
    ]),
    AdminPermissionGroup('marketplace', 'Marketplace', Icons.storefront_rounded, <AdminPermission>[
      AdminPermission('market.view', 'View listings'),
      // Students list without anyone's approval: a listing
      // goes live as soon as it is posted. Staff only review
      // reports and remove or restore listings.
      AdminPermission('market.review', 'Review reported listings'),
      AdminPermission('market.remove', 'Remove listings'),
      AdminPermission('market.restore', 'Restore listings'),
      AdminPermission('market.analytics', 'View marketplace analytics'),
    ]),
    AdminPermissionGroup('education', 'Educational (Egyptian Arabic)', Icons.translate_rounded, <AdminPermission>[
      AdminPermission('edu.view', 'View decks'),
      AdminPermission('edu.create', 'Create decks'),
      AdminPermission('edu.edit', 'Edit decks'),
      AdminPermission('edu.delete', 'Delete decks'),
      AdminPermission('edu.audio', 'Upload educational audio'),
      AdminPermission('edu.publish', 'Publish decks'),
      AdminPermission('edu.unpublish', 'Unpublish decks'),
    ]),
    AdminPermissionGroup('map', 'Campus Map', Icons.map_rounded, <AdminPermission>[
      AdminPermission('map.view', 'View locations'),
      AdminPermission('map.add', 'Add locations'),
      AdminPermission('map.edit', 'Edit locations'),
      AdminPermission('map.delete', 'Delete locations'),
      AdminPermission('map.publish', 'Publish map updates'),
    ]),
    // Explore NUB (campus photos in the menu), separate from
    // NUB Map. No built-in role has these; the Super Admin
    // grants them to whoever should manage the photos.
    AdminPermissionGroup('explore', 'Explore NUB', Icons.photo_library_rounded, <AdminPermission>[
      AdminPermission('explore.add', 'Add Explore NUB photos with their place name'),
      AdminPermission('explore.edit', 'Rename Explore NUB places'),
      AdminPermission('explore.delete', 'Remove Explore NUB photos'),
    ]),
    // Live Spaces limits (rooms live at once, speakers,
    // listeners, room length). No built-in role has it.
    AdminPermissionGroup('spaces', 'Live Spaces', Icons.graphic_eq_rounded, <AdminPermission>[
      AdminPermission('spaces.configure', 'Change Live Spaces limits'),
    ]),
    AdminPermissionGroup('ai', 'NUBi', Icons.auto_awesome_rounded, <AdminPermission>[
      AdminPermission('ai.analytics', 'View aggregated AI analytics'),
      AdminPermission('ai.individual', 'View individual student AI usage'),
      AdminPermission('ai.export', 'Export usage reports'),
      AdminPermission('ai.configure', 'Modify approved AI configurations'),
    ]),
    AdminPermissionGroup('communications', 'Communications', Icons.campaign_rounded, <AdminPermission>[
      AdminPermission('comms.create', 'Create announcements'),
      AdminPermission('comms.edit', 'Edit announcements'),
      AdminPermission('comms.schedule', 'Schedule announcements'),
      AdminPermission('comms.publish', 'Publish announcements'),
      AdminPermission('comms.notify', 'Send notifications'),
      AdminPermission('comms.reports', 'View delivery reports'),
    ]),
    AdminPermissionGroup('support', 'Community Support', Icons.support_agent_rounded, <AdminPermission>[
      AdminPermission('support.view', 'View support requests'),
      AdminPermission('support.manage', 'Manage support cases'),
    ]),
    AdminPermissionGroup('team', 'Admin Team', Icons.admin_panel_settings_rounded, <AdminPermission>[
      AdminPermission('team.view', 'View administrators'),
    ]),
    AdminPermissionGroup('security', 'Security', Icons.policy_rounded, <AdminPermission>[
      AdminPermission('security.audit', 'View security and audit logs'),
      // Top-level only: lets a senior administrator read the
      // confidential restrictions and notes of OTHER roles
      // and administrators (never their own). No built-in
      // role includes it; only the Super Admin can grant it.
      AdminPermission('security.confidential', 'Inspect confidential restrictions (top-level only)'),
    ]),
  ];

  static final Map<String, AdminPermission> _byKey = <String, AdminPermission>{
    for (final AdminPermissionGroup group in groups)
      for (final AdminPermission permission in group.permissions) permission.key: permission,
  };

  static Set<String> get allKeys => _byKey.keys.toSet();

  static String labelOf(String key) => _byKey[key]?.label ?? key;

  static bool isKnown(String key) => _byKey.containsKey(key);
}

//===================================================
// DASHBOARD SECTIONS
//===================================================

enum AdminSection {
  overview,
  analytics,
  users,
  verification,
  team,
  content,
  posts,
  stories,
  nubuzz,
  marketplace,
  ai,
  arabic,
  spaces,
  messaging,
  map,
  honorary,
  announcements,
  reports,
  security,
  settings,
}

class AdminSectionInfo {
  const AdminSectionInfo(this.section, this.title, this.icon, this.anyOf, {this.superAdminOnly = false});

  final AdminSection section;
  final String title;
  final IconData icon;

  /// Visible to anyone holding at least one of these.
  final Set<String> anyOf;
  final bool superAdminOnly;
}

abstract final class AdminSections {
  static const List<AdminSectionInfo> all = <AdminSectionInfo>[
    AdminSectionInfo(AdminSection.overview, 'Overview', Icons.space_dashboard_rounded, <String>{'dashboard.overview'}),
    AdminSectionInfo(AdminSection.analytics, 'Analytics', Icons.insights_rounded, <String>{'dashboard.analytics'}),
    AdminSectionInfo(AdminSection.users, 'Users', Icons.people_alt_rounded, <String>{'users.view'}),
    AdminSectionInfo(AdminSection.verification, 'Verification Management', Icons.verified_rounded, <String>{'verification.view', 'badges.view'}),
    AdminSectionInfo(AdminSection.team, 'Admin Team and Permissions', Icons.admin_panel_settings_rounded, <String>{'team.view'}),
    AdminSectionInfo(AdminSection.content, 'Content Management', Icons.article_rounded, <String>{'content.view'}),
    AdminSectionInfo(AdminSection.posts, 'Posts and Feed', Icons.dynamic_feed_rounded, <String>{'content.view', 'moderation.view'}),
    AdminSectionInfo(AdminSection.stories, 'Stories', Icons.auto_stories_rounded, <String>{'content.view', 'moderation.view'}),
    AdminSectionInfo(AdminSection.nubuzz, 'NUBuzz', Icons.play_circle_rounded, <String>{'moderation.view', 'content.view'}),
    AdminSectionInfo(AdminSection.marketplace, 'Marketplace', Icons.storefront_rounded, <String>{'market.view'}),
    AdminSectionInfo(AdminSection.ai, 'NUBi', Icons.auto_awesome_rounded, <String>{'ai.analytics'}),
    AdminSectionInfo(AdminSection.arabic, 'Egyptian Arabic Decks', Icons.translate_rounded, <String>{'edu.view'}),
    AdminSectionInfo(AdminSection.spaces, 'Live Spaces', Icons.graphic_eq_rounded, <String>{'moderation.view', 'spaces.configure'}),
    AdminSectionInfo(AdminSection.messaging, 'Messaging', Icons.forum_rounded, <String>{'dashboard.analytics_detailed'}),
    AdminSectionInfo(AdminSection.map, 'Campus Map', Icons.map_rounded, <String>{'map.view'}),
    AdminSectionInfo(AdminSection.honorary, 'Honorary Recognition', Icons.military_tech_rounded, <String>{'honorary.manage'}),
    AdminSectionInfo(AdminSection.announcements, 'Announcements and Notifications', Icons.campaign_rounded, <String>{'comms.create', 'comms.reports'}),
    AdminSectionInfo(AdminSection.reports, 'Reports and Moderation', Icons.shield_rounded, <String>{'moderation.view'}),
    AdminSectionInfo(AdminSection.security, 'Security and Audit Logs', Icons.policy_rounded, <String>{'security.audit'}),
    AdminSectionInfo(AdminSection.settings, 'Platform Settings', Icons.tune_rounded, <String>{}, superAdminOnly: true),
  ];

  static AdminSectionInfo of(AdminSection section) =>
      all.firstWhere((AdminSectionInfo info) => info.section == section);
}

//===================================================
// ROLES: WHAT THE APPOINTED ADMINISTRATOR SEES
//===================================================

class AdminRoleTemplate {
  const AdminRoleTemplate({
    required this.id,
    required this.title,
    required this.purpose,
    required this.responsibilities,
    required this.permissions,
    this.reportsTo = 'Super Admin',
  });

  final String id;
  final String title;
  final String purpose;
  final String reportsTo;
  final List<String> responsibilities;
  final List<String> permissions;
}

abstract final class AdminRoles {
  static const String superAdminId = 'super_admin';

  static const AdminRoleTemplate superAdmin = AdminRoleTemplate(
    id: superAdminId,
    title: 'Super Admin',
    purpose:
        'Exercise complete administrative authority over Nubify, manage the platform, protect its users, oversee administrators, and ensure secure and reliable operations.',
    reportsTo: 'No other administrator. The Super Admin is the highest administrative authority.',
    responsibilities: <String>[
      'Overall platform administration and security.',
      'Admin team and permission management.',
      'User and verification management.',
      'Platform content management and moderation oversight.',
      'Feature management and platform analytics.',
      'Platform policies, configuration and administrative accountability.',
      'Final decisions on escalated matters.',
    ],
    permissions: <String>[],
  );

  static const List<AdminRoleTemplate> builtIn = <AdminRoleTemplate>[
    AdminRoleTemplate(
      id: 'moderator',
      title: 'Moderator',
      purpose: 'Maintain a safe, respectful, and policy-compliant Nubify community.',
      responsibilities: <String>[
        'Review reported content.',
        'Investigate community violations.',
        'Moderate posts, comments, stories, and NUBuzz videos.',
        'Review user complaints.',
        'Enforce community guidelines.',
        'Escalate serious cases to the Super Admin.',
      ],
      permissions: <String>[
        'dashboard.overview',
        'moderation.view',
        'moderation.review',
        'moderation.dismiss',
        'moderation.remove',
        'moderation.warn',
        'moderation.escalate',
        'content.view',
        'users.view',
        'users.search',
        'users.profile',
      ],
    ),
    AdminRoleTemplate(
      id: 'verification_officer',
      title: 'Verification Officer',
      purpose: 'Handle student identity and account verification.',
      responsibilities: <String>[
        'Review student verification applications.',
        'Check submitted verification information.',
        'Confirm whether applications meet requirements.',
        'Handle incomplete applications.',
        'Maintain verification records.',
        'Escalate suspicious applications.',
      ],
      permissions: <String>[
        'dashboard.overview',
        'verification.view',
        'verification.review',
        'verification.approve',
        'verification.reject',
        'verification.request_info',
        'badges.view',
        'badges.blue_assign',
        'users.view',
        'users.search',
        'users.profile',
        'moderation.escalate',
      ],
    ),
    AdminRoleTemplate(
      id: 'marketplace_manager',
      title: 'Marketplace Manager',
      purpose: 'Maintain the safety, quality, and administration of the Nubify Marketplace.',
      responsibilities: <String>[
        'Monitor reported listings.',
        'Enforce marketplace policies.',
        'Review prohibited products and services.',
        'Investigate marketplace complaints.',
        'Maintain marketplace quality.',
      ],
      permissions: <String>[
        'dashboard.overview',
        'market.view',
        'market.review',
        'market.remove',
        'market.restore',
        'market.analytics',
        'moderation.escalate',
      ],
    ),
    AdminRoleTemplate(
      id: 'content_manager',
      title: 'Content Manager',
      purpose: 'Manage official Nubify content and platform-wide content presentation.',
      responsibilities: <String>[
        'Manage official Nubify posts and stories.',
        'Organise global pinned posts.',
        'Prepare announcements.',
        'Maintain official platform content.',
        'Coordinate content publishing.',
      ],
      permissions: <String>[
        'dashboard.overview',
        'content.view',
        'content.create',
        'content.edit',
        'content.publish',
        'content.unpublish',
        'content.pin',
        'content.unpin',
        'comms.create',
        'comms.edit',
        'moderation.escalate',
      ],
    ),
    AdminRoleTemplate(
      id: 'educational_manager',
      title: 'Educational Manager',
      purpose: "Manage Nubify's educational content and learning resources.",
      responsibilities: <String>[
        'Maintain educational resources.',
        'Create Egyptian Arabic learning decks.',
        'Organise educational content.',
        'Maintain vocabulary and translations.',
        'Manage audio learning materials.',
        'Ensure published materials are accurate.',
      ],
      permissions: <String>[
        'dashboard.overview',
        'edu.view',
        'edu.create',
        'edu.edit',
        'edu.audio',
        'edu.publish',
        'edu.unpublish',
        'moderation.escalate',
      ],
    ),
    AdminRoleTemplate(
      id: 'campus_map_manager',
      title: 'Campus Map Manager',
      purpose: 'Maintain accurate campus maps and location information.',
      responsibilities: <String>[
        'Maintain campus locations.',
        'Add buildings and facilities.',
        'Update location information and coordinates.',
        'Organise map categories.',
        'Keep navigation information accurate.',
      ],
      permissions: <String>[
        'dashboard.overview',
        'map.view',
        'map.add',
        'map.edit',
        'map.publish',
        'moderation.escalate',
      ],
    ),
    AdminRoleTemplate(
      id: 'ai_analytics_manager',
      title: 'AI Analytics Manager',
      purpose: 'Monitor NUBi usage, educational engagement, and AI resource consumption.',
      responsibilities: <String>[
        'Monitor AI usage.',
        'Analyse study-session activity.',
        'Monitor token consumption.',
        'Review educational engagement.',
        'Identify unusual usage patterns.',
        'Prepare usage reports.',
      ],
      permissions: <String>[
        'dashboard.overview',
        'ai.analytics',
        'ai.export',
        'moderation.escalate',
      ],
    ),
    AdminRoleTemplate(
      id: 'community_support_manager',
      title: 'Community Support Manager',
      purpose: 'Handle user complaints, support requests, and community-related issues.',
      responsibilities: <String>[
        'Review support requests.',
        'Respond to user complaints.',
        'Help resolve account issues.',
        'Escalate serious complaints.',
        'Maintain support records.',
      ],
      permissions: <String>[
        'dashboard.overview',
        'support.view',
        'support.manage',
        'users.view',
        'users.search',
        'users.profile',
        'moderation.escalate',
      ],
    ),
    AdminRoleTemplate(
      id: 'communications_manager',
      title: 'Communications Manager',
      purpose: 'Manage official announcements and authorised platform communications.',
      responsibilities: <String>[
        'Prepare official announcements.',
        'Organise communication campaigns.',
        'Manage announcement schedules.',
        'Target appropriate audiences.',
        'Monitor notification delivery.',
      ],
      permissions: <String>[
        'dashboard.overview',
        'comms.create',
        'comms.edit',
        'comms.schedule',
        'comms.publish',
        'comms.reports',
        'moderation.escalate',
      ],
    ),
  ];

  static AdminRoleTemplate? builtInById(String id) {
    for (final AdminRoleTemplate role in builtIn) {
      if (role.id == id) return role;
    }
    return null;
  }
}

/// Appointment states.
abstract final class AdminStatus {
  static const String active = 'active';
  static const String suspended = 'suspended';
  static const String inactive = 'inactive';
  static const String revoked = 'revoked';

  static const List<String> all = <String>[active, suspended, inactive, revoked];

  static String label(String status) => switch (status) {
    active => 'Active',
    suspended => 'Suspended',
    inactive => 'Inactive',
    revoked => 'Appointment revoked',
    _ => status,
  };
}

/// Account states a user can be put in.
abstract final class AccountStatus {
  static const String active = 'active';
  static const String restricted = 'restricted';
  static const String suspended = 'suspended';
  static const String banned = 'banned';

  static String label(String status) => switch (status) {
    restricted => 'Restricted',
    suspended => 'Suspended',
    banned => 'Banned',
    _ => 'Active',
  };
}

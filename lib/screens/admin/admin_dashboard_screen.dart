import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_catalog.dart';
import '../../services/admin/admin_service.dart';
import '../../widgets/admin/admin_ui.dart';
import '../../widgets/admin/nubify_verification_badge.dart';
import 'admin_more_pages.dart';

//===================================================
// NUBIFY ADMIN DASHBOARD
//
// One screen for every official. The sections shown are
// only the ones the signed-in administrator may open; the
// Super Admin sees all twenty. Each page checks again,
// and Firestore rules check every read and write.
//===================================================

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

/// The extra page for escalated matters (not one of the 20).
const String _escalations = 'escalations';

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final Stream<AdminAccess> _access = AdminService.watchMyAccess();
  String _current = AdminSection.overview.name;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AdminAccess>(
      stream: _access,
      builder: (BuildContext context, AsyncSnapshot<AdminAccess> snap) {
        if (!snap.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final AdminAccess access = snap.data!;
        if (!access.isOfficial) {
          return Scaffold(
            appBar: AppBar(),
            body: const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized),
          );
        }

        final List<AdminSectionInfo> sections = AdminSections.all.where(access.canSee).toList();
        final bool showEscalations = access.isSuperAdmin || access.can('moderation.escalate');
        if (!sections.any((AdminSectionInfo s) => s.section.name == _current) && _current != _escalations) {
          _current = sections.isEmpty ? _escalations : sections.first.section.name;
        }

        final String title = _current == _escalations
            ? 'Escalated matters'
            : AdminSections.all.firstWhere((AdminSectionInfo s) => s.section.name == _current).title;
        final Widget page = _current == _escalations
            ? AdminEscalationsPage(access: access)
            : adminSectionPage(
                context,
                AdminSection.values.firstWhere((AdminSection s) => s.name == _current),
                access,
              );

        Widget nav({required bool closeDrawer}) => _AdminNav(
          access: access,
          sections: sections,
          showEscalations: showEscalations,
          current: _current,
          onSelect: (String id) {
            setState(() => _current = id);
            if (closeDrawer) Navigator.pop(context);
          },
        );

        final List<Widget> actions = <Widget>[
          IconButton(
            tooltip: context.tr('My Role and Responsibilities'),
            icon: const Icon(Icons.badge_rounded),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const MyAdminRoleScreen()),
            ),
          ),
        ];

        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            final bool wide = box.maxWidth >= 900;
            if (wide) {
              return Scaffold(
                body: Row(
                  children: <Widget>[
                    SizedBox(width: 280, child: Material(color: AdminColors.card(context), child: SafeArea(child: nav(closeDrawer: false)))),
                    VerticalDivider(width: 1, color: AdminColors.line(context)),
                    Expanded(
                      child: Scaffold(
                        appBar: AppBar(title: Text(context.tr(title)), actions: actions),
                        body: KeyedSubtree(key: ValueKey<String>(_current), child: page),
                      ),
                    ),
                  ],
                ),
              );
            }
            return Scaffold(
              appBar: AppBar(title: Text(context.tr(title)), actions: actions),
              drawer: Drawer(child: SafeArea(child: nav(closeDrawer: true))),
              body: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(key: ValueKey<String>(_current), child: page),
              ),
            );
          },
        );
      },
    );
  }
}

class _AdminNav extends StatelessWidget {
  const _AdminNav({
    required this.access,
    required this.sections,
    required this.showEscalations,
    required this.current,
    required this.onSelect,
  });

  final AdminAccess access;
  final List<AdminSectionInfo> sections;
  final bool showEscalations;
  final String current;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    Widget item(String id, String label, IconData icon) {
      final bool selected = id == current;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
        child: ListTile(
          dense: true,
          selected: selected,
          selectedTileColor: AdminColors.sky.withValues(alpha: 0.14),
          selectedColor: AdminColors.sky,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: Icon(icon, size: 20),
          title: Text(context.tr(label), style: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w600)),
          onTap: () => onSelect(id),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 6),
          child: Row(
            children: <Widget>[
              const Text(
                'Nubify',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AdminColors.sky),
              ),
              const SizedBox(width: 6),
              Text(context.tr('Admin'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w300)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 16, 14),
          child: Row(
            children: <Widget>[
              NubifyVerificationBadge(
                level: access.isSuperAdmin ? NubifyBadgeLevel.gold : NubifyBadgeLevel.green,
                size: 18,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  context.tr(access.roleTitle),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: access.isSuperAdmin ? AdminColors.gold : AdminColors.green,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (final AdminSectionInfo s in sections) item(s.section.name, s.title, s.icon),
        if (showEscalations) ...<Widget>[
          const Divider(height: 18, indent: 16, endIndent: 16),
          item(_escalations, access.isSuperAdmin ? 'Escalated matters' : 'My escalations', Icons.upgrade_rounded),
        ],
      ],
    );
  }
}

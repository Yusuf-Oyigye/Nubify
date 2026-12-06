import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_service.dart';
import '../../widgets/admin/admin_ui.dart';

//===================================================
// CSV EXPORT
//
// Daily totals and the audit log need dashboard.export;
// the user list (no emails or phone numbers) is the Super
// Admin's only. Files are shared from the phone.
//===================================================

/// A CSV text (RFC 4180): fields with commas, quotes or line
/// breaks are quoted, and quotes doubled.
String adminCsv(List<List<Object?>> rows) {
  String cell(Object? value) {
    final String text = value is Timestamp
        ? value.toDate().toUtc().toIso8601String()
        : value is DateTime
        ? value.toUtc().toIso8601String()
        : value is List
        ? value.join('; ')
        : (value ?? '').toString();
    final bool quote = text.contains(',') || text.contains('"') || text.contains('\n') || text.contains('\r');
    return quote ? '"${text.replaceAll('"', '""')}"' : text;
  }

  return rows.map((List<Object?> row) => row.map(cell).join(',')).join('\r\n');
}

Future<void> adminShareCsv(BuildContext context, String name, String csv) async {
  final Directory dir = await getTemporaryDirectory();
  final File file = File('${dir.path}/$name.csv');
  await file.writeAsString('﻿$csv');
  await SharePlus.instance.share(ShareParams(files: <XFile>[XFile(file.path, mimeType: 'text/csv')], subject: name));
}

class AdminExportPanel extends StatelessWidget {
  const AdminExportPanel({super.key, required this.access});

  final AdminAccess access;

  Future<void> _export(BuildContext context, String name, Future<List<List<Object?>>> Function() rows) async {
    try {
      adminSnack(context, 'Preparing the file…');
      final List<List<Object?>> data = await rows();
      if (!context.mounted) return;
      await adminShareCsv(context, name, adminCsv(data));
    } catch (error) {
      if (context.mounted) adminSnack(context, adminError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final FirebaseFirestore db = FirebaseFirestore.instance;
    return AdminPanel(
      title: 'Export (CSV)',
      subtitle: 'Opens in Excel or Google Sheets. Times are in UTC.',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          OutlinedButton.icon(
            icon: const Icon(Icons.table_chart_rounded),
            label: Text(context.tr('Daily totals')),
            onPressed: () => _export(context, 'nubify_daily_totals', () async {
              final QuerySnapshot<Map<String, dynamic>> snap =
                  await db.collection('adminDailyStats').orderBy('day', descending: true).limit(400).get();
              return <List<Object?>>[
                <Object?>['day (Cairo)', 'new users', 'active users', 'posts', 'reports'],
                for (final QueryDocumentSnapshot<Map<String, dynamic>> d in snap.docs)
                  <Object?>[d.data()['day'], d.data()['newUsers'], d.data()['activeUsers'], d.data()['posts'], d.data()['reports']],
              ];
            }),
          ),
          if (access.can('security.audit'))
            OutlinedButton.icon(
              icon: const Icon(Icons.policy_rounded),
              label: Text(context.tr('Audit log')),
              onPressed: () => _export(context, 'nubify_audit_log', () async {
                final QuerySnapshot<Map<String, dynamic>> snap =
                    await db.collection('adminAudit').orderBy('createdAt', descending: true).limit(1000).get();
                return <List<Object?>>[
                  <Object?>['time', 'administrator id', 'administrator', 'role', 'action', 'target type', 'target id', 'target', 'details', 'before', 'after'],
                  for (final QueryDocumentSnapshot<Map<String, dynamic>> d in snap.docs)
                    <Object?>[
                      d.data()['createdAt'],
                      d.data()['actorUid'],
                      d.data()['actorName'],
                      d.data()['actorRole'],
                      d.data()['action'],
                      d.data()['targetType'],
                      d.data()['targetId'],
                      d.data()['targetName'],
                      d.data()['details'],
                      d.data()['before'],
                      d.data()['after'],
                    ],
                ];
              }),
            ),
          if (access.isSuperAdmin)
            OutlinedButton.icon(
              icon: const Icon(Icons.people_alt_rounded),
              label: Text(context.tr('Users (no emails)')),
              onPressed: () => _export(context, 'nubify_users', () async {
                final List<List<Object?>> rows = <List<Object?>>[
                  <Object?>['username', 'full name', 'faculty', 'joined', 'last active', 'status', 'badge'],
                ];
                QueryDocumentSnapshot<Map<String, dynamic>>? last;
                for (;;) {
                  Query<Map<String, dynamic>> q = db.collection('users').orderBy(FieldPath.documentId).limit(500);
                  if (last != null) q = q.startAfterDocument(last);
                  final QuerySnapshot<Map<String, dynamic>> snap = await q.get();
                  for (final QueryDocumentSnapshot<Map<String, dynamic>> d in snap.docs) {
                    rows.add(<Object?>[
                      d.data()['username'],
                      d.data()['fullName'],
                      d.data()['faculty'],
                      d.data()['createdAt'],
                      d.data()['lastActiveAt'],
                      d.data()['accountStatus'] ?? 'active',
                      d.data()['verifiedBadge'],
                    ]);
                  }
                  if (snap.docs.length < 500) break;
                  last = snap.docs.last;
                }
                return rows;
              }),
            ),
        ],
      ),
    );
  }
}

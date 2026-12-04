import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../screens/common/report_screen.dart';
import '../../services/profile/profile_service.dart';

//===============================
// REPORT USER
//
// Opens the full-screen report: pick why, optionally
// say more, then Report.
//===============================

Future<void> showReportUserDialog({
  required BuildContext context,
  required String targetUid,
}) async {
  final ProfileService service = ProfileService();

  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);

  final String thanks = context.tr('Report submitted. Thank you.');

  final bool sent = await NubifyReportScreen.open(
    context,
    NubifyReportScreen(
      title: 'Report user',
      question: 'Why are you reporting this person?',
      icon: Icons.person_off_outlined,
      reasons: const <String>[
        'Spam',
        'Harassment',
        'Scam or fraud',
        'Inappropriate content',
        'Impersonation',
        'Other',
      ],
      onSubmit: (String reason, String details) => service.reportUser(
        targetUid: targetUid,
        reason: reason,
        details: details,
      ),
    ),
  );

  if (sent) {
    messenger?.showSnackBar(SnackBar(content: Text(thanks)));
  }
}

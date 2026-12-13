import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

//===================================================
// AN ANNOUNCEMENT FROM NUBIFY
// (opened from its notification)
//===================================================

class AnnouncementScreen extends StatelessWidget {
  const AnnouncementScreen({super.key, required this.announcementId});

  final String announcementId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Announcement'))),
      body: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        future: FirebaseFirestore.instance.collection('announcements').doc(announcementId).get(),
        builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
          if (snap.hasError) {
            return Center(child: Text(context.tr('This announcement is no longer available.')));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final Map<String, dynamic>? a = snap.data!.data();
          if (a == null) return Center(child: Text(context.tr('This announcement is no longer available.')));
          final String image = (a['imageUrl'] ?? '').toString();
          final DateTime? at = (a['publishedAt'] as Timestamp?)?.toDate();
          return ListView(
            padding: const EdgeInsets.all(18),
            children: <Widget>[
              Row(
                children: <Widget>[
                  const NubifyVerificationBadge(level: NubifyBadgeLevel.gold, size: 22),
                  const SizedBox(width: 8),
                  Text('Nubify', style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (at != null) ...<Widget>[
                    const SizedBox(width: 8),
                    Text(
                      '${at.day.toString().padLeft(2, '0')}/${at.month.toString().padLeft(2, '0')}/${at.year}',
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Text((a['title'] ?? '').toString(), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.25)),
              if (image.startsWith('http')) ...<Widget>[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image(image: CachedNetworkImageProvider(image), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ),
              ],
              const SizedBox(height: 14),
              SelectableText((a['body'] ?? '').toString(), style: const TextStyle(fontSize: 16, height: 1.5)),
            ],
          );
        },
      ),
    );
  }
}

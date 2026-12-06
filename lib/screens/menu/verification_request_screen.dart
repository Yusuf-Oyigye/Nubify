import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

//===================================================
// APPLY FOR THE BLUE BADGE
//
// verificationRequests/{uid}: one request per person.
// Verification Officers approve, reject or ask for more
// information from the Admin Dashboard; the student sees
// the status and the reason here and gets a notification.
//===================================================

class VerificationRequestScreen extends StatefulWidget {
  const VerificationRequestScreen({super.key});

  @override
  State<VerificationRequestScreen> createState() => _VerificationRequestScreenState();
}

class _VerificationRequestScreenState extends State<VerificationRequestScreen> {
  final TextEditingController _message = TextEditingController();
  bool _sending = false;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send({required bool resend}) async {
    final String text = _message.text.trim();
    if (text.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Write at least a sentence about why you should be verified.'))),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final DocumentReference<Map<String, dynamic>> ref =
          FirebaseFirestore.instance.collection('verificationRequests').doc(_uid);
      if (resend) {
        await ref.update(<String, dynamic>{
          'status': 'pending',
          'message': text,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        await ref.set(<String, dynamic>{
          'uid': _uid,
          'status': 'pending',
          'message': text,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      _message.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('Request sent. You will get a notification with the answer.'))),
        );
      }
    } catch (error) {
      debugPrint('Verification request: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('Could not send the request. Please try again.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _form({required bool resend}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          controller: _message,
          minLines: 4,
          maxLines: 8,
          maxLength: 1000,
          decoration: InputDecoration(
            labelText: context.tr(resend ? 'Your answer' : 'Why should your account be verified?'),
            hintText: context.tr('For example: what you do on Nubify, your faculty, your student role.'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: const Color(0xFF29B6F6)),
          onPressed: _sending ? null : () => _send(resend: resend),
          icon: const Icon(Icons.send_rounded),
          label: Text(context.tr(resend ? 'Send again' : 'Send request')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_uid.isEmpty) return const Scaffold(body: SizedBox.shrink());
    final FirebaseFirestore db = FirebaseFirestore.instance;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Apply for the Blue badge'))),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: db.collection('users').doc(_uid).snapshots(),
        builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> me) {
          final String badge = (me.data?.data()?['verifiedBadge'] ?? '').toString();
          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: db.collection('verificationRequests').doc(_uid).snapshots(),
            builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
              if (!snap.hasData || !me.hasData) return const Center(child: CircularProgressIndicator());
              final Map<String, dynamic>? r = snap.data!.data();
              final String status = (r?['status'] ?? '').toString();
              final String reason = (r?['publicReason'] ?? '').toString();
              final List<Widget> children = <Widget>[
                Row(
                  children: <Widget>[
                    const NubifyVerificationBadge(level: NubifyBadgeLevel.blue, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        context.tr('The Blue badge shows an active, trusted member of the NUB community. A Verification Officer reviews every request.'),
                        style: const TextStyle(height: 1.4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
              ];
              if (badge == 'blue' || badge == 'green' || badge == 'gold') {
                children.add(Text(context.tr('Your account is already verified.'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)));
              } else if (r == null) {
                children.add(_form(resend: false));
              } else if (status == 'pending') {
                children.add(_StatusCard(icon: Icons.hourglass_top_rounded, color: const Color(0xFFF59E0B), text: context.tr('Your request is being reviewed.')));
              } else if (status == 'needs_info') {
                children
                  ..add(_StatusCard(icon: Icons.help_outline_rounded, color: const Color(0xFF29B6F6), text: '${context.tr('Nubify needs more information')}: $reason'))
                  ..add(const SizedBox(height: 14))
                  ..add(_form(resend: true));
              } else if (status == 'rejected') {
                children
                  ..add(_StatusCard(icon: Icons.info_outline_rounded, color: Colors.grey, text: '${context.tr('Your request was not approved')}: $reason'))
                  ..add(const SizedBox(height: 14))
                  ..add(_form(resend: true));
              } else if (status == 'approved') {
                children.add(_StatusCard(icon: Icons.verified_rounded, color: const Color(0xFF22B567), text: context.tr('Your request was approved.')));
              }
              return ListView(padding: const EdgeInsets.all(18), children: children);
            },
          );
        },
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.35))),
        ],
      ),
    );
  }
}

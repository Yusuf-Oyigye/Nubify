import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';

//===================================================
// MARKETPLACE SAFETY WARNING
//
// At the top of Marketplace: Nubify only connects
// buyers and sellers. The deal is between the two
// people in DM, so receive the item before paying.
//===================================================

class MarketplaceSafetyWarning extends StatelessWidget {
  const MarketplaceSafetyWarning({super.key});

  static const Color _amber = Color(0xFFF59E0B);

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color ink = dark ? const Color(0xFFFDE68A) : const Color(0xFF7C4A03);

    return Semantics(
      container: true,
      label: context.tr('Buy and sell safely'),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 14, 12),
        decoration: BoxDecoration(
          color: _amber.withValues(alpha: dark ? 0.16 : 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _amber.withValues(alpha: 0.7), width: 1.2),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Icon(Icons.warning_amber_rounded, color: _amber, size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    context.tr('Buy and sell safely'),
                    style: TextStyle(
                      color: ink,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    context.tr(
                      'Buying and selling is an agreement between the two users in DM. Make sure you receive the item before making payment.',
                    ),
                    style: TextStyle(
                      color: ink,
                      fontSize: 13,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

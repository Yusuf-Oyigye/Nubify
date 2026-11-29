import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';

//===================================================
// MARKETPLACE SAFETY WARNING
//
// A slim strip at the top of Marketplace: the deal is
// between the buyer and seller in chat (Nubify only
// connects them), so pay only after receiving the item.
//
// Two lines on most phones (three in long languages,
// never cut off), so the first Fresh Listings card
// still peeks at the bottom.
//===================================================

class MarketplaceSafetyWarning extends StatelessWidget {
  const MarketplaceSafetyWarning({super.key});

  static const Color _amber = Color(0xFFF59E0B);

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color ink = dark ? const Color(0xFFFDE68A) : const Color(0xFF7C4A03);

    final String deal = context.tr('Buyer and seller deal directly in chat.');
    final String pay = context.tr('Pay only after you receive the item.');

    return Semantics(
      container: true,
      label: '$deal $pay',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
        decoration: BoxDecoration(
          color: _amber.withValues(alpha: dark ? 0.16 : 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _amber.withValues(alpha: 0.7)),
        ),
        child: Row(
          children: <Widget>[
            const Icon(Icons.warning_amber_rounded, color: _amber, size: 18),
            const SizedBox(width: 7),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                      text: deal,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    TextSpan(text: ' $pay'),
                  ],
                ),
                style: TextStyle(
                  color: ink,
                  fontSize: 12.5,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

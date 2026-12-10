import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';

//===================================================
// PREVIOUS / NEXT (the steps after signing up)
//
// Previous goes back a step (greyed out on the first
// step); Next goes on ("Continue to Nubify" on the last).
//===================================================

class NubifyStepButtons extends StatelessWidget {
  const NubifyStepButtons({
    super.key,
    required this.onPrevious,
    required this.onNext,
    this.nextLabel,
  });

  /// Null on the first step.
  final VoidCallback? onPrevious;

  final VoidCallback? onNext;

  /// Defaults to "Next".
  final String? nextLabel;

  static const Color _blue = Color(0xFF29B6F6);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 2,
            child: OutlinedButton.icon(
              onPressed: onPrevious,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                side: BorderSide(
                  color: onPrevious == null
                      ? Theme.of(context).disabledColor
                      : _blue,
                ),
                foregroundColor: _blue,
              ),
              icon: const Icon(Icons.arrow_back_rounded),
              label: Text(
                context.tr('Previous'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: FilledButton(
              onPressed: onNext,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: _blue,
                foregroundColor: Colors.white,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      nextLabel ?? context.tr('Next'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.arrow_forward_rounded, size: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

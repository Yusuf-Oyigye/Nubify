import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';

//===================================================
// REPORT (FULL SCREEN)
//
// One screen for reporting a post, NUBuzz video, story,
// user or Marketplace listing: pick why, optionally say
// more, then Report. Reports are private.
//===================================================

class NubifyReportScreen extends StatefulWidget {
  const NubifyReportScreen({
    super.key,
    required this.title,
    required this.question,
    required this.reasons,
    required this.onSubmit,
    this.detailsRequiredFor = const <String>{},
    this.icon = Icons.flag_outlined,
  });

  /// e.g. "Report post".
  final String title;

  /// e.g. "Why are you reporting this post?"
  final String question;

  /// English reasons (shown translated, saved in English).
  final List<String> reasons;

  /// Reasons that need a few words (e.g. Marketplace
  /// "Other"); for every other reason they are optional.
  final Set<String> detailsRequiredFor;

  final IconData icon;

  /// Sends the report. Throws to show an error and stay.
  final Future<void> Function(String reason, String details) onSubmit;

  /// True when a report was sent.
  static Future<bool> open(BuildContext context, NubifyReportScreen screen) async {
    final bool? sent = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(fullscreenDialog: true, builder: (_) => screen),
    );
    return sent == true;
  }

  @override
  State<NubifyReportScreen> createState() => _NubifyReportScreenState();
}

class _NubifyReportScreenState extends State<NubifyReportScreen> {
  static const Color _red = Color(0xFFEF4444);

  final TextEditingController _details = TextEditingController();
  String? _reason;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _details.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  bool get _needsDetails =>
      _reason != null && widget.detailsRequiredFor.contains(_reason);

  bool get _canSend =>
      !_sending && _reason != null && (!_needsDetails || _details.text.trim().isNotEmpty);

  Future<void> _send() async {
    final String? reason = _reason;
    if (reason == null) return;
    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    try {
      await widget.onSubmit(reason, _details.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      debugPrint('Report error: $error');
      if (!mounted) return;
      setState(() => _sending = false);
      final String message = error.toString().replaceFirst(RegExp(r'^(Exception|Bad state): '), '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            message.length < 120 ? context.tr(message) : context.tr('Unable to submit report.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_sending,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: context.tr('Close'),
            icon: const Icon(Icons.close_rounded),
            onPressed: _sending ? null : () => Navigator.of(context).pop(false),
          ),
          title: Text(
            context.tr(widget.title),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 150),
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: FilledButton.icon(
              onPressed: _canSend ? _send : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: _red,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
              ),
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                    )
                  : const Icon(Icons.flag_rounded),
              label: Text(
                context.tr('Report'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _red.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(widget.icon, color: _red),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    context.tr(widget.question),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, height: 1.25),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              context.tr(
                'Your report is private. The person will not know who reported them. Our team will review it.',
              ),
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 16),
            RadioGroup<String>(
              groupValue: _reason,
              onChanged: (String? value) {
                if (!_sending && value != null) setState(() => _reason = value);
              },
              child: Column(
                children: <Widget>[
                  for (final String reason in widget.reasons)
                    _ReasonTile(reason: reason, selected: reason == _reason),
                ],
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: _reason == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: TextField(
                        controller: _details,
                        enabled: !_sending,
                        minLines: 3,
                        maxLines: 6,
                        maxLength: 1000,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          labelText: _needsDetails
                              ? context.tr('Tell us more (required)')
                              : context.tr('Tell us more (optional)'),
                          hintText: context.tr('Explain what happened...'),
                          alignLabelWithHint: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReasonTile extends StatelessWidget {
  const _ReasonTile({required this.reason, required this.selected});

  final String reason;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    const Color red = Color(0xFFEF4444);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? red.withValues(alpha: 0.08) : colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? red.withValues(alpha: 0.6) : colors.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: RadioListTile<String>(
          value: reason,
          activeColor: red,
          controlAffinity: ListTileControlAffinity.trailing,
          title: Text(
            context.tr(reason),
            style: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

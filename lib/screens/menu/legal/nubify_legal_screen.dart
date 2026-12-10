import 'package:flutter/material.dart';

import '../../../l10n/nubify_text.dart';
import '../../../widgets/common/translatable_text.dart';
import '../../../widgets/menu/nubify_menu_components.dart';
import 'nubify_legal_content.dart';

//===================================================
// NUBIFY — PRIVACY POLICY / TERMS AND CONDITIONS
//
// A modern reading page: a coloured header with the
// date, "At a glance" with the key points, a contents
// list (tap a title to jump to it), then each numbered
// section on its own card with a Translate button.
//===================================================

enum NubifyLegalType { terms, privacy }

class NubifyLegalScreen extends StatefulWidget {
  const NubifyLegalScreen({super.key, required this.type});

  final NubifyLegalType type;

  @override
  State<NubifyLegalScreen> createState() => _NubifyLegalScreenState();
}

class _NubifyLegalScreenState extends State<NubifyLegalScreen> {
  late final LegalDocument _doc = widget.type == NubifyLegalType.terms
      ? nubifyTermsAndConditions
      : nubifyPrivacyPolicy;

  late final List<GlobalKey> _keys = <GlobalKey>[
    for (int i = 0; i < _doc.sections.length; i++) GlobalKey(),
  ];

  void _jumpTo(int index) {
    final BuildContext? target = _keys[index].currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      alignment: 0.02,
    );
  }

  @override
  Widget build(BuildContext context) {
    final LegalDocument doc = _doc;
    final Color accent = doc.color;

    return Scaffold(
      backgroundColor: NubifyMenuColors.background(context),
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            pinned: true,
            expandedHeight: 228,
            backgroundColor: NubifyMenuColors.background(context),
            foregroundColor: NubifyMenuColors.primaryText(context),
            surfaceTintColor: Colors.transparent,
            title: Text(
              context.tr(doc.title),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.pin,
              background: _Header(doc: doc),
            ),
          ),
          // Built all at once (not lazily), so Contents can
          // jump to any section.
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
            sliver: SliverToBoxAdapter(
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _Card(
                  child: Text(
                    context.tr(doc.intro),
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.6,
                      color: NubifyMenuColors.primaryText(context),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _Glance(doc: doc),
                const SizedBox(height: 12),
                _Contents(doc: doc, onTap: _jumpTo),
                const SizedBox(height: 18),
                for (int i = 0; i < doc.sections.length; i++)
                  Padding(
                    key: _keys[i],
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _SectionCard(
                      number: i + 1,
                      section: doc.sections[i],
                      accent: accent,
                    ),
                  ),
                const SizedBox(height: 6),
                Center(
                  child: Text(
                    '${context.tr('Last updated')}: $nubifyLegalUpdated',
                    style: TextStyle(
                      color: NubifyMenuColors.secondaryText(context),
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Center(
                  child: Text(
                    'Nubify · Campus Social',
                    style: TextStyle(
                      color: NubifyMenuColors.secondaryText(context),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.doc});

  final LegalDocument doc;

  @override
  Widget build(BuildContext context) {
    final Color accent = doc.color;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color.lerp(accent, Colors.black, 0.55)!,
            const Color(0xFF0B1F3F),
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 60, 20, 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                ),
                child: Icon(doc.icon, color: Colors.white, size: 34),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      context.tr(doc.title),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Nubify · Campus Social',
                      style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(Icons.event_rounded, color: Colors.white, size: 14),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${context.tr('Last updated')}: $nubifyLegalUpdated',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.all(18)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: NubifyMenuColors.surface(context),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: NubifyMenuColors.stroke(context)),
      ),
      child: child,
    );
  }
}

class _Glance extends StatelessWidget {
  const _Glance({required this.doc});

  final LegalDocument doc;

  @override
  Widget build(BuildContext context) {
    final Color accent = doc.color;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.bolt_rounded, color: accent),
              const SizedBox(width: 6),
              Text(
                context.tr('At a glance'),
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: NubifyMenuColors.primaryText(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final String point in doc.glance)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.check_circle_rounded, color: accent, size: 19),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      context.tr(point),
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.45,
                        color: NubifyMenuColors.primaryText(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Contents extends StatelessWidget {
  const _Contents({required this.doc, required this.onTap});

  final LegalDocument doc;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return _Card(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
            child: Text(
              context.tr('Contents'),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: NubifyMenuColors.primaryText(context),
              ),
            ),
          ),
          for (int i = 0; i < doc.sections.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onTap(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 28,
                      child: Text(
                        '${i + 1}.',
                        style: TextStyle(
                          color: doc.color,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        context.tr(doc.sections[i].title),
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: NubifyMenuColors.primaryText(context),
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: NubifyMenuColors.secondaryText(context),
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.number,
    required this.section,
    required this.accent,
  });

  final int number;
  final LegalSection section;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(section.icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${context.tr('Section')} $number',
                      style: TextStyle(
                        color: accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                    Text(
                      context.tr(section.title),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: NubifyMenuColors.primaryText(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TranslatableText(
            text: section.body,
            builder: (String shown) => LegalBody(text: shown, accent: accent),
          ),
        ],
      ),
    );
  }
}

/// Paragraphs, and lines starting with "• " as a list.
class LegalBody extends StatelessWidget {
  const LegalBody({super.key, required this.text, required this.accent});

  final String text;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = TextStyle(
      fontSize: 14.5,
      height: 1.6,
      color: NubifyMenuColors.primaryText(context),
    );
    final List<Widget> children = <Widget>[];
    for (final String raw in text.split('\n')) {
      final String line = raw.trimRight();
      if (line.trim().isEmpty) {
        children.add(const SizedBox(height: 8));
        continue;
      }
      final String trimmed = line.trimLeft();
      if (trimmed.startsWith('•')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 9, right: 10, left: 2),
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                  ),
                ),
                Expanded(
                  child: SelectableText(trimmed.substring(1).trimLeft(), style: style),
                ),
              ],
            ),
          ),
        );
      } else {
        children.add(SelectableText(line, style: style));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

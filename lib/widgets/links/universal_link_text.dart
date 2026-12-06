import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../models/links/link_preview.dart';

import '../../services/links/link_preview_service.dart';
import '../../services/links/nubify_link_router.dart';

import '../../utils/feed/mentions.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../utils/links/link_detector.dart';

import 'universal_link_preview_card.dart';
import '../../l10n/nubify_text.dart';

//===================================================
// UNIVERSAL LINK TEXT
//
// Links open in the app or browser; @usernames show in
// sky blue and open that person's profile; long text is
// cut short: tap the text (or "See more") to open it, and
// tap again (or "See less") to close it.
//===================================================

/// Sky blue used for @mentions and "See more".
const Color kNubifyMentionColor = Color(0xFF29B6F6);

class UniversalLinkText extends StatefulWidget {
  const UniversalLinkText({
    super.key,
    required this.text,
    this.style,
    this.showPreview = true,
    this.compactPreview = false,
    this.maxLines,
    this.overflow,
    this.leadingSpan,
    this.trailingSpan,
    this.collapsedMaxLines,
    this.mentionColor = kNubifyMentionColor,
  });

  final String text;

  final TextStyle? style;

  final bool showPreview;
  final bool compactPreview;

  final int? maxLines;
  final TextOverflow? overflow;
  final InlineSpan? leadingSpan;
  final InlineSpan? trailingSpan;

  // When set, text longer than this many lines is cut off with a
  // "See more" button that reveals the rest. It measures the
  // width it is given, so never put it inside IntrinsicHeight or
  // IntrinsicWidth (it cannot be measured there and the whole
  // row stops showing).
  final int? collapsedMaxLines;

  /// Colour of @usernames (bold). Chat bubbles pass the
  /// text colour so mentions stay readable on them.
  final Color mentionColor;

  @override
  State<UniversalLinkText> createState() => _UniversalLinkTextState();
}

class _UniversalLinkTextState extends State<UniversalLinkText> {
  LinkPreviewService? _service;

  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  Future<LinkPreview>? _previewFuture;

  String? _url;

  bool _expanded = false;

  static final RegExp _pattern = RegExp(
    r'((?:https?:\/\/|www\.)[^\s]+)',
    caseSensitive: false,
  );

  //===================================================
  // INIT
  //===================================================

  @override
  void initState() {
    super.initState();

    _prepare();
  }

  @override
  void didUpdateWidget(covariant UniversalLinkText oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.text != widget.text ||
        oldWidget.showPreview != widget.showPreview) {
      _prepare();
    }

    if (oldWidget.text != widget.text) {
      _expanded = false;
    }
  }

  //===================================================
  // PREPARE
  //===================================================

  void _prepare() {
    _url = LinkDetector.firstLink(widget.text);

    if (_url == null || !widget.showPreview) {
      _previewFuture = null;

      return;
    }

    _previewFuture = (_service ??= LinkPreviewService()).getPreview(_url!);
  }

  //===================================================
  // LINK SPANS
  //===================================================

  List<InlineSpan> _spans() {
    for (final TapGestureRecognizer item in _recognizers) {
      item.dispose();
    }

    _recognizers.clear();

    final List<InlineSpan> result = <InlineSpan>[];

    int start = 0;

    for (final RegExpMatch match in _pattern.allMatches(widget.text)) {
      if (match.start > start) {
        _addPlain(widget.text.substring(start, match.start), result);
      }

      final String raw = match.group(0) ?? '';

      final String clean = LinkDetector.cleanUrl(raw);

      final String trailing = raw.substring(clean.length.clamp(0, raw.length));

      final TapGestureRecognizer recognizer = TapGestureRecognizer()
        ..onTap = () {
          NubifyLinkRouter.open(context, clean);
        };

      _recognizers.add(recognizer);

      result.add(
        TextSpan(
          text: clean,

          recognizer: recognizer,

          style: const TextStyle(
            color: Color(0xFF80D8FF),

            decoration: TextDecoration.underline,

            decorationColor: Color(0xFF80D8FF),

            fontWeight: FontWeight.w600,
          ),
        ),
      );

      if (trailing.isNotEmpty) {
        result.add(TextSpan(text: trailing));
      }

      start = match.end;
    }

    if (start < widget.text.length) {
      _addPlain(widget.text.substring(start), result);
    }

    return result;
  }

  // Text between links, with each @username made tappable.
  void _addPlain(String text, List<InlineSpan> result) {
    int start = 0;

    for (final RegExpMatch match in Mentions.pattern.allMatches(text)) {
      final String name = Mentions.nameOf(match);
      if (name.length < 3) continue;

      final int end = match.start + 1 + name.length;

      if (match.start > start) {
        result.add(TextSpan(text: text.substring(start, match.start)));
      }

      final TapGestureRecognizer recognizer = TapGestureRecognizer()
        ..onTap = () => _openMention(name);

      _recognizers.add(recognizer);

      // Shown as the person's full name once it is known.
      final String? fullName = Mentions.cachedName(name);
      if (fullName == null) {
        _loadMentionName(name);
      }

      result.add(
        TextSpan(
          text: fullName != null && fullName.isNotEmpty
              ? NubifyNames.display(fullName)
              : text.substring(match.start, end),
          recognizer: recognizer,
          style: TextStyle(
            color: widget.mentionColor,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

      start = end;
    }

    if (start < text.length) {
      result.add(TextSpan(text: text.substring(start)));
    }
  }

  final Set<String> _mentionsAsked = <String>{};

  void _loadMentionName(String username) {
    if (!_mentionsAsked.add(username.toLowerCase())) return;
    Mentions.loadName(username).then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _openMention(String username) async {
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    final String notFound = context.tr('No one on Nubify is called @{username}.', {
      'username': username,
    });

    final String? uid = await Mentions.uidFor(username);

    if (!mounted) return;

    if (uid == null) {
      messenger?.showSnackBar(SnackBar(content: Text(notFound)));
      return;
    }

    navigator.pushNamed('/profile', arguments: uid);
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    //===========================================
    // CHECK IF MESSAGE IS ONLY A LINK
    //===========================================

    final String? onlyUrl = _url;

    final bool isLinkOnly =
        widget.showPreview &&
        widget.leadingSpan == null &&
        widget.trailingSpan == null &&
        onlyUrl != null &&
        LinkDetector.cleanUrl(widget.text.trim()) == onlyUrl;
    final TextSpan span = TextSpan(
      style: widget.style,
      children: <InlineSpan>[
        if (widget.leadingSpan != null) widget.leadingSpan!,
        ..._spans(),
        if (widget.trailingSpan != null) widget.trailingSpan!,
      ],
    );

    final int? collapsedMaxLines = widget.collapsedMaxLines;

    final Widget fullText = Text.rich(
      span,

      maxLines: widget.maxLines,

      overflow: widget.overflow ?? TextOverflow.clip,
    );

    // Long text: "See more" opens it, then "See less"
    // closes it again (like Facebook and X).
    final Widget textWidget = collapsedMaxLines == null
        ? fullText
        : !_expanded
        ? _buildCollapsibleText(span, collapsedMaxLines)
        : LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) =>
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    // In a box of fixed height the text gives way,
                    // so "See less" always stays on screen.
                    if (constraints.hasBoundedHeight)
                      Flexible(child: _tapToToggle(fullText, expand: false))
                    else
                      _tapToToggle(fullText, expand: false),
                    _moreOrLess(context.tr('See less'), expand: false),
                  ],
                ),
          );

    if (_previewFuture == null) {
      return textWidget;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (!isLinkOnly) ...<Widget>[textWidget, const SizedBox(height: 8)],

        FutureBuilder<LinkPreview>(
          future: _previewFuture,

          builder: (BuildContext context, AsyncSnapshot<LinkPreview> snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return _PreviewSkeleton(compact: widget.compactPreview);
            }

            if (!snapshot.hasData) {
              return const SizedBox.shrink();
            }

            return UniversalLinkPreviewCard(
              preview: snapshot.data!,

              compact: widget.compactPreview,
            );
          },
        ),
      ],
    );
  }

  //===================================================
  // COLLAPSIBLE TEXT ("SEE MORE")
  //===================================================

  Widget _buildCollapsibleText(TextSpan span, int maxLines) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Measure with the same base style Text.rich applies, so the
        // button only appears when the text really is cut off.
        final TextPainter painter = TextPainter(
          text: TextSpan(
            style: DefaultTextStyle.of(context).style,
            children: <InlineSpan>[span],
          ),
          maxLines: maxLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);

        final bool isCutOff = painter.didExceedMaxLines;

        painter.dispose();

        if (!isCutOff) {
          return Text.rich(span);
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _tapToToggle(
              Text.rich(
                span,

                maxLines: maxLines,

                overflow: TextOverflow.ellipsis,
              ),
              expand: true,
            ),

            _moreOrLess(context.tr('See more'), expand: true),
          ],
        );
      },
    );
  }

  // Tapping the text itself opens or closes it (links and
  // @names inside it still open what they point to).
  Widget _tapToToggle(Widget text, {required bool expand}) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        setState(() {
          _expanded = expand;
        });
      },
      child: text,
    );
  }

  // The sky-blue "See more" / "See less" under the text.
  Widget _moreOrLess(String label, {required bool expand}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {
          _expanded = expand;
        });
      },
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 2),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: kNubifyMentionColor,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    for (final TapGestureRecognizer item in _recognizers) {
      item.dispose();
    }

    _recognizers.clear();

    super.dispose();
  }
}

//===================================================
// LOADING PREVIEW
//===================================================

class _PreviewSkeleton extends StatefulWidget {
  const _PreviewSkeleton({required this.compact});

  final bool compact;

  @override
  State<_PreviewSkeleton> createState() => _PreviewSkeletonState();
}

class _PreviewSkeletonState extends State<_PreviewSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,

      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,

      builder: (_, _) {
        final double opacity = 0.07 + _controller.value * 0.08;

        return Container(
          width: double.infinity,

          height: widget.compact ? 88 : 145,

          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: opacity),

            borderRadius: BorderRadius.circular(17),

            border: Border.all(color: Colors.white10),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }
}

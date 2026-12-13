import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/stories/story.dart';
import '../../widgets/links/universal_link_text.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

//===================================================
// POST PREVIEW
//
// Shown when Post is tapped: the post as people will
// see it, and everyone who will be tagged. Remove a
// tag with its ✕, go back to edit, or Share.
//===================================================

class PostPreviewMedia {
  const PostPreviewMedia({required this.path, required this.isVideo});

  final String path;
  final bool isVideo;
}

class PostPreviewScreen extends StatefulWidget {
  const PostPreviewScreen({
    super.key,
    required this.name,
    this.uid = '',
    required this.username,
    required this.photoUrl,
    required this.caption,
    required this.media,
    required this.tagged,
    required this.onShare,
    this.onTaggedChanged,
    this.pollQuestion = '',
    this.pollOptions = const <String>[],
    this.isNUBuzz = false,
  });

  final String name;

  /// Yours (for the verification badge beside your name).
  final String uid;
  final String username;
  final String photoUrl;
  final String caption;
  final List<PostPreviewMedia> media;
  final List<StoryPerson> tagged;
  final String pollQuestion;
  final List<String> pollOptions;
  final bool isNUBuzz;

  /// Shares the post with these tags. Returns the new
  /// post id, or null when it failed (the screen stays).
  final Future<String?> Function(List<StoryPerson> tagged) onShare;

  /// Told when a tag is removed, so going back to edit
  /// keeps the change.
  final ValueChanged<List<StoryPerson>>? onTaggedChanged;

  /// The new post id once shared, or null when the person
  /// went back to edit.
  static Future<String?> open(BuildContext context, PostPreviewScreen screen) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => screen),
    );
  }

  @override
  State<PostPreviewScreen> createState() => _PostPreviewScreenState();
}

class _PostPreviewScreenState extends State<PostPreviewScreen> {
  static const Color _sky = kNubifyMentionColor;

  late final List<StoryPerson> _tagged = List<StoryPerson>.of(widget.tagged);
  final PageController _pages = PageController();
  int _page = 0;
  bool _sharing = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _share() async {
    setState(() => _sharing = true);
    final String? postId = await widget.onShare(List<StoryPerson>.of(_tagged));
    if (!mounted) return;
    if (postId == null) {
      setState(() => _sharing = false);
      return;
    }
    Navigator.of(context).pop(postId);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_sharing,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: context.tr('Back to edit'),
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _sharing ? null : () => Navigator.of(context).pop(),
          ),
          title: Text(
            context.tr('Preview'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _sharing ? null : _share,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: _sky,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            icon: _sharing
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                  )
                : const Icon(Icons.send_rounded),
            label: Text(
              context.tr('Share post'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
          children: <Widget>[
            Text(
              context.tr('This is how your post will look. Check it before you share.'),
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13.5),
            ),
            const SizedBox(height: 12),
            _postCard(colors),
            const SizedBox(height: 22),
            _taggedSection(colors),
          ],
        ),
      ),
    );
  }

  //===================================================
  // THE POST
  //===================================================

  Widget _postCard(ColorScheme colors) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Row(
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox.square(
                    dimension: 44,
                    child: widget.photoUrl.isEmpty
                        ? ColoredBox(
                            color: _sky.withValues(alpha: 0.15),
                            child: const Icon(Icons.person_rounded),
                          )
                        : Image(
                            image: CachedNetworkImageProvider(widget.photoUrl),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const Icon(Icons.person_rounded),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      NameWithBadge(
                        uid: widget.uid,
                        text: widget.name.isEmpty ? '@${widget.username}' : widget.name,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                      ),
                      Text(
                        widget.username.isEmpty
                            ? context.tr('Just now')
                            : '@${widget.username} · ${context.tr('Just now')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (widget.caption.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: UniversalLinkText(
                text: widget.caption.trim(),
                compactPreview: true,
                style: TextStyle(color: colors.onSurface, fontSize: 15.5, height: 1.4),
              ),
            ),
          if (widget.media.isNotEmpty) _mediaPager(),
          if (widget.pollOptions.isNotEmpty) _poll(colors),
          if (widget.isNUBuzz)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.play_circle_outline_rounded, color: _sky, size: 20),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      context.tr('This single video will also appear in NUBuzz.'),
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _mediaPager() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AspectRatio(
        aspectRatio: 4 / 5,
        child: Stack(
          children: <Widget>[
            PageView.builder(
              controller: _pages,
              itemCount: widget.media.length,
              onPageChanged: (int page) => setState(() => _page = page),
              itemBuilder: (BuildContext context, int index) {
                final PostPreviewMedia item = widget.media[index];
                if (item.isVideo) {
                  return const ColoredBox(
                    color: Color(0xFF111827),
                    child: Center(
                      child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 64),
                    ),
                  );
                }
                return Image.file(File(item.path), fit: BoxFit.cover);
              },
            ),
            if (widget.media.length > 1)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_page + 1}/${widget.media.length}',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _poll(ColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.pollQuestion.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                widget.pollQuestion.trim(),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
          for (final String option in widget.pollOptions)
            Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _sky.withValues(alpha: 0.55)),
              ),
              child: Text(option, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          Text(
            context.tr('Voting lasts 24 hours'),
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  //===================================================
  // TAGGED PEOPLE (REMOVABLE)
  //===================================================

  Widget _taggedSection(ColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Icon(Icons.person_pin_outlined, color: _sky, size: 22),
            const SizedBox(width: 6),
            Text(
              context.tr('Tagged people ({count})', {'count': _tagged.length}),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          _tagged.isEmpty
              ? context.tr('No one is tagged.')
              : context.tr('They will be told about this post. Tap ✕ to remove a tag.'),
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 8),
        for (final StoryPerson person in _tagged)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: ListTile(
              leading: CircleAvatar(
                backgroundImage: person.photoUrl.isEmpty ? null : CachedNetworkImageProvider(person.photoUrl),
                child: person.photoUrl.isEmpty ? const Icon(Icons.person) : null,
              ),
              title: NameWithBadge(
                uid: person.uid,
                text: person.displayName,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text('@${person.username}', maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: context.tr('Remove tag'),
                icon: const Icon(Icons.close_rounded),
                onPressed: _sharing
                    ? null
                    : () {
                        setState(() => _tagged.remove(person));
                        widget.onTaggedChanged?.call(List<StoryPerson>.of(_tagged));
                      },
              ),
            ),
          ),
      ],
    );
  }
}

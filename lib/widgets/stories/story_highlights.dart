import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/stories/story.dart';
import '../../models/stories/story_highlight.dart';
import '../../screens/stories/edit_highlight_screen.dart';
import '../../screens/stories/story_archive_screen.dart';
import '../../screens/stories/story_viewer_screen.dart';
import '../../services/stories/story_highlight_service.dart';
import '../../services/stories/story_service.dart';
import 'heart_story_avatar.dart';

//===================================================
// HEART-SHAPED STORY HIGHLIGHTS
//
// Instagram-style highlights, but each one is a heart
// (like Nubify's Story avatars) instead of a circle.
//===================================================

const Color _nubifyBlue = Color(0xFF29B6F6);

// Covers already loaded, so scrolling or rebuilding the
// profile does not fetch them again.
final Map<String, Future<NubifyStory?>> _coverCache =
    <String, Future<NubifyStory?>>{};

Future<NubifyStory?> _cover(String storyId) {
  if (storyId.isEmpty) {
    return Future<NubifyStory?>.value(null);
  }
  return _coverCache.putIfAbsent(
    storyId,
    () => StoryService().getStory(storyId),
  );
}

//===================================================
// ONE HEART: ring + Story preview (or a "+" for New)
//===================================================

class HeartHighlightCover extends StatelessWidget {
  const HeartHighlightCover({
    super.key,
    this.story,
    this.storyId = '',
    this.size = 60,
    this.ringColor,
    this.isNew = false,
    this.busy = false,
    this.imageUrl = '',
    this.imageFile,
  });

  /// The cover Story, if already loaded.
  final NubifyStory? story;

  /// Otherwise its id, loaded here.
  final String storyId;

  /// A cover photo from the gallery (saved). Wins over
  /// the Story when set.
  final String imageUrl;

  /// A gallery photo just picked, not saved yet.
  final File? imageFile;

  final double size;
  final Color? ringColor;

  /// The "New" heart with a "+".
  final bool isNew;

  /// Shows a spinner while the highlight opens.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    // A grey ring around every highlight, like Instagram's.
    final Color ring =
        ringColor ?? (dark ? const Color(0xFF8E8E93) : const Color(0xFFBDBDBD));

    Widget storyCover() {
      if (story != null) {
        return StoryArchivePreview(story: story!);
      }
      return FutureBuilder<NubifyStory?>(
        future: _cover(storyId),
        builder: (context, snapshot) {
          final NubifyStory? loaded = snapshot.data;
          return loaded == null
              ? ColoredBox(color: colors.surfaceContainerHighest)
              : StoryArchivePreview(story: loaded);
        },
      );
    }

    final File? file = imageFile;
    Widget inside;
    if (file != null) {
      inside = Image.file(file, fit: BoxFit.cover);
    } else if (imageUrl.trim().isNotEmpty) {
      inside = CachedNetworkImage(
        imageUrl: imageUrl.trim(),
        fit: BoxFit.cover,
        memCacheWidth: 360,
        placeholder: (_, _) =>
            ColoredBox(color: colors.surfaceContainerHighest),
        errorWidget: (_, _, _) => storyCover(),
      );
    } else if (isNew) {
      inside = ColoredBox(
        color: colors.surfaceContainerHighest,
        child: Center(
          child: Icon(
            Icons.add_rounded,
            size: size * .42,
            color: colors.onSurface,
          ),
        ),
      );
    } else {
      inside = storyCover();
    }

    // The Home Story heart: 76 wide for 70 high. The grey
    // ring runs round the outside and the picture sits
    // inside it with a small gap, like a highlight circle on
    // Instagram.
    final double height = size + 6;
    final double width = height * 76 / 70;
    final double ringWidth = size >= 90 ? 2.2 : 1.8;
    final double gap = ringWidth + (size >= 90 ? 4 : 3);

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: gap * 76 / 70,
              vertical: gap,
            ),
            child: ClipPath(clipper: const HomeHeartClipper(), child: inside),
          ),
          IgnorePointer(
            child: CustomPaint(
              painter: HomeHeartBorderPainter(
                color: ring,
                strokeWidth: ringWidth,
              ),
            ),
          ),
          if (busy)
            Center(
              child: SizedBox.square(
                dimension: size * .34,
                child: const CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: _nubifyBlue,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeartWithLabel extends StatelessWidget {
  const _HeartWithLabel({
    super.key,
    required this.heart,
    required this.label,
    required this.onTap,
    this.onLongPress,
  });

  final Widget heart;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        width: 80,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            heart,
            const SizedBox(height: 3),
            // Two short lines fit "New highlight" in every
            // language.
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: DefaultTextStyle.of(context).style.color,
                fontSize: 12,
                height: 1.15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

//===================================================
// THE ROW ON THE PROFILE
//
// Only shown once the person has a highlight. Owner:
// "Add highlight" first, then their highlights (long-press
// one to edit or delete it).
//===================================================

class ProfileHighlightsRow extends StatefulWidget {
  const ProfileHighlightsRow({
    super.key,
    required this.uid,
    required this.isOwner,
  });

  final String uid;
  final bool isOwner;

  @override
  State<ProfileHighlightsRow> createState() => _ProfileHighlightsRowState();
}

class _ProfileHighlightsRowState extends State<ProfileHighlightsRow> {
  final StoryHighlightService _service = StoryHighlightService();
  late Stream<List<StoryHighlight>> _highlights = _service.watch(widget.uid);
  String? _opening;

  @override
  void didUpdateWidget(covariant ProfileHighlightsRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _highlights = _service.watch(widget.uid);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _open(StoryHighlight highlight) async {
    if (_opening != null) {
      return;
    }
    setState(() => _opening = highlight.id);
    try {
      final List<NubifyStory> stories = await _service.loadStories(
        highlight.storyIds,
      );
      if (!mounted) {
        return;
      }
      if (stories.isEmpty) {
        _snack(context.tr('This highlight has no Stories.'));
        return;
      }
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              StoryViewerScreen(stories: stories, allowExpiredStories: true),
        ),
      );
    } catch (error) {
      debugPrint('Open highlight: $error');
      if (mounted) {
        _snack(context.tr('Could not open this highlight.'));
      }
    } finally {
      if (mounted) {
        setState(() => _opening = null);
      }
    }
  }

  Future<void> _manage(StoryHighlight highlight) async {
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(context.tr('Edit highlight')),
              onTap: () => Navigator.pop(sheetContext, 'edit'),
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline_rounded,
                color: Colors.redAccent,
              ),
              title: Text(
                context.tr('Delete highlight'),
                style: const TextStyle(color: Colors.redAccent),
              ),
              onTap: () => Navigator.pop(sheetContext, 'delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (!mounted || choice == null) {
      return;
    }

    if (choice == 'edit') {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => EditHighlightScreen(highlight: highlight),
        ),
      );
      return;
    }

    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('Delete this highlight?')),
        content: Text(context.tr('The Stories stay in your archive.')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('Delete')),
          ),
        ],
      ),
    );
    if (sure != true) {
      return;
    }
    try {
      await _service.delete(highlight);
    } catch (error) {
      debugPrint('Delete highlight: $error');
      if (mounted) {
        _snack(context.tr('Could not delete the highlight.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<StoryHighlight>>(
      stream: _highlights,
      builder: (context, snapshot) {
        final List<StoryHighlight> highlights =
            snapshot.data ?? const <StoryHighlight>[];

        // Like Instagram: the row (and its "Add highlight") only
        // shows once you have a highlight. Make the first one
        // from a Story (its Highlight button, e.g. from your
        // Story Archive); delete them all and the row goes.
        if (highlights.isEmpty) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: SizedBox(
            height: 108,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: <Widget>[
                if (widget.isOwner)
                  _HeartWithLabel(
                    heart: const HeartHighlightCover(isNew: true),
                    label: context.tr('Add highlight'),
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const EditHighlightScreen(),
                      ),
                    ),
                  ),
                for (final StoryHighlight highlight in highlights)
                  _HeartWithLabel(
                    key: ValueKey<String>('highlight-${highlight.id}'),
                    heart: HeartHighlightCover(
                      storyId: highlight.coverId,
                      imageUrl: highlight.coverUrl,
                      busy: _opening == highlight.id,
                    ),
                    label: highlight.title,
                    onTap: () => _open(highlight),
                    onLongPress: widget.isOwner
                        ? () => _manage(highlight)
                        : null,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

//===================================================
// "ADD TO HIGHLIGHT" (from your own Story)
//===================================================

Future<void> showAddToHighlightSheet(
  BuildContext context,
  NubifyStory story,
) async {
  final StoryHighlightService service = StoryHighlightService();
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

  void snack(String message) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  final Object? picked = await showModalBottomSheet<Object>(
    context: context,
    backgroundColor: const Color(0xFF171717),
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Theme(
        data: ThemeData.dark(),
        child: DefaultTextStyle(
          style: const TextStyle(color: Colors.white),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                context.tr('Add to highlight'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 112,
                child: StreamBuilder<List<StoryHighlight>>(
                  stream: service.watch(story.uid),
                  builder: (context, snapshot) {
                    final List<StoryHighlight> highlights =
                        snapshot.data ?? const <StoryHighlight>[];

                    return ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: <Widget>[
                        _HeartWithLabel(
                          heart: const HeartHighlightCover(
                            isNew: true,
                            ringColor: Colors.white54,
                          ),
                          label: context.tr('Add highlight'),
                          onTap: () => Navigator.pop(sheetContext, 'new'),
                        ),
                        for (final StoryHighlight highlight in highlights)
                          _HeartWithLabel(
                            heart: Stack(
                              clipBehavior: Clip.none,
                              children: <Widget>[
                                HeartHighlightCover(
                                  storyId: highlight.coverId,
                                  imageUrl: highlight.coverUrl,
                                  ringColor: Colors.white54,
                                ),
                                if (highlight.storyIds.contains(story.storyId))
                                  const Positioned(
                                    right: 2,
                                    bottom: 4,
                                    child: CircleAvatar(
                                      radius: 10,
                                      backgroundColor: _nubifyBlue,
                                      child: Icon(
                                        Icons.check_rounded,
                                        size: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            label: highlight.title,
                            onTap: () => Navigator.pop(sheetContext, highlight),
                          ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    ),
  );

  if (!context.mounted || picked == null) {
    return;
  }

  if (picked is StoryHighlight) {
    if (picked.storyIds.contains(story.storyId)) {
      snack(context.tr('Already in {title}', {'title': picked.title}));
      return;
    }
    try {
      await service.addStory(picked, story.storyId);
      if (context.mounted) {
        snack(context.tr('Added to {title}', {'title': picked.title}));
      }
    } catch (error) {
      debugPrint('Add to highlight: $error');
      if (context.mounted) {
        snack(context.tr('Could not save the highlight. Please try again.'));
      }
    }
    return;
  }

  // New highlight: just a name, like Instagram.
  final String? title = await showDialog<String>(
    context: context,
    builder: (dialogContext) =>
        _NewHighlightDialog(initial: context.tr('Highlights')),
  );
  if (title == null || !context.mounted) {
    return;
  }
  try {
    final String clean = StoryHighlightService.cleanTitle(title);
    await service.create(
      title: clean,
      storyIds: <String>[story.storyId],
      coverStoryId: story.storyId,
    );
    if (context.mounted) {
      snack(context.tr('Added to {title}', {'title': clean}));
    }
  } catch (error) {
    debugPrint('New highlight: $error');
    if (context.mounted) {
      snack(context.tr('Could not save the highlight. Please try again.'));
    }
  }
}

class _NewHighlightDialog extends StatefulWidget {
  const _NewHighlightDialog({required this.initial});

  final String initial;

  @override
  State<_NewHighlightDialog> createState() => _NewHighlightDialogState();
}

class _NewHighlightDialogState extends State<_NewHighlightDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('New highlight')),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: StoryHighlight.maxTitleLength,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: context.tr('Highlight name')),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _name.text),
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}

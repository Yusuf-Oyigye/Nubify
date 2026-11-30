import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/stories/story.dart';
import '../../models/stories/story_highlight.dart';
import '../../services/stories/story_highlight_service.dart';
import '../../services/stories/story_service.dart';
import '../../widgets/stories/story_highlights.dart';
import 'story_archive_screen.dart';

//===================================================
// NEW / EDIT HIGHLIGHT
//
// Like Instagram's "Edit" screen: the heart cover with
// "Edit cover", the name, then two tabs:
// - Selected: the Stories in this highlight.
// - Stories: your whole archive; tap to add or remove.
//===================================================

class EditHighlightScreen extends StatefulWidget {
  const EditHighlightScreen({super.key, this.highlight});

  /// null for a new highlight.
  final StoryHighlight? highlight;

  @override
  State<EditHighlightScreen> createState() => _EditHighlightScreenState();
}

class _EditHighlightScreenState extends State<EditHighlightScreen> {
  static const Color _blue = Color(0xFF29B6F6);

  final StoryHighlightService _highlights = StoryHighlightService();
  late final Stream<List<NubifyStory>> _archive = StoryService()
      .watchMyStoryArchive();

  late final TextEditingController _name = TextEditingController(
    text: widget.highlight?.title ?? '',
  );

  late final Set<String> _selected = <String>{
    ...?widget.highlight?.storyIds,
  };
  late String _coverId = widget.highlight?.coverId ?? '';
  bool _saving = false;

  bool get _isNew => widget.highlight == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isNew && _name.text.isEmpty) {
      _name.text = context.tr('Highlights');
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _toggle(String storyId) {
    setState(() {
      if (!_selected.remove(storyId)) {
        if (_selected.length >= StoryHighlight.maxStories) {
          return;
        }
        _selected.add(storyId);
      }
      if (!_selected.contains(_coverId)) {
        _coverId = '';
      }
    });
  }

  /// Picked Stories in playing order (oldest first).
  List<NubifyStory> _picked(List<NubifyStory> oldestFirst) =>
      oldestFirst.where((s) => _selected.contains(s.storyId)).toList();

  String _cover(List<NubifyStory> picked) {
    if (_selected.contains(_coverId)) {
      return _coverId;
    }
    return picked.isEmpty ? '' : picked.first.storyId;
  }

  Future<void> _editCover(List<NubifyStory> picked) async {
    final String? chosen = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(
        builder: (_) =>
            EditHighlightCoverScreen(stories: picked, coverId: _cover(picked)),
      ),
    );
    if (chosen != null && mounted) {
      setState(() => _coverId = chosen);
    }
  }

  Future<void> _save(List<NubifyStory> oldestFirst) async {
    final List<NubifyStory> picked = _picked(oldestFirst);
    if (picked.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.tr('Choose at least one Story.'))),
        );
      return;
    }

    setState(() => _saving = true);
    final List<String> ids = picked.map((s) => s.storyId).toList();
    try {
      final StoryHighlight? existing = widget.highlight;
      if (existing == null) {
        await _highlights.create(
          title: _name.text,
          storyIds: ids,
          coverStoryId: _cover(picked),
        );
      } else {
        await _highlights.update(
          existing.id,
          title: _name.text,
          storyIds: ids,
          coverStoryId: _cover(picked),
        );
      }
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (error) {
      debugPrint('Save highlight: $error');
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                context.tr('Could not save the highlight. Please try again.'),
              ),
            ),
          );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<NubifyStory>>(
      stream: _archive,
      builder: (context, snapshot) {
        final List<NubifyStory> oldestFirst =
            (snapshot.data ?? const <NubifyStory>[]).reversed.toList();
        final List<NubifyStory> picked = _picked(oldestFirst);
        final String coverId = _cover(picked);
        NubifyStory? cover;
        for (final NubifyStory story in picked) {
          if (story.storyId == coverId) {
            cover = story;
          }
        }

        return DefaultTabController(
          length: 2,
          initialIndex: _isNew ? 1 : 0,
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                _isNew ? context.tr('New highlight') : context.tr('Edit highlight'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              actions: <Widget>[
                if (_saving)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _blue,
                      ),
                    ),
                  )
                else
                  TextButton(
                    onPressed: () => _save(oldestFirst),
                    child: Text(
                      context.tr('Done'),
                      style: const TextStyle(
                        color: _blue,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
            body: Column(
              children: <Widget>[
                const SizedBox(height: 4),
                HeartHighlightCover(
                  story: cover,
                  size: 96,
                  ringColor: Theme.of(context).colorScheme.outline,
                ),
                TextButton(
                  onPressed: picked.isEmpty ? null : () => _editCover(picked),
                  child: Text(
                    context.tr('Edit cover'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: TextField(
                    controller: _name,
                    maxLength: StoryHighlight.maxTitleLength,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: context.tr('Highlight name'),
                    ),
                  ),
                ),
                TabBar(
                  indicatorColor: _blue,
                  labelColor: Theme.of(context).colorScheme.onSurface,
                  tabs: <Widget>[
                    Tab(text: '${context.tr('Selected')} (${picked.length})'),
                    Tab(text: context.tr('Stories')),
                  ],
                ),
                Expanded(
                  child: snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData
                      ? const Center(
                          child: CircularProgressIndicator(color: _blue),
                        )
                      : TabBarView(
                          children: <Widget>[
                            _grid(picked),
                            _grid(oldestFirst),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _grid(List<NubifyStory> stories) {
    if (stories.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Text(
            context.tr('No archived Stories yet'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return StoryArchiveGrid(
      stories: stories,
      selectedIds: _selected,
      onTap: (index) => _toggle(stories[index].storyId),
    );
  }
}

//===================================================
// EDIT COVER: pick which Story shows in the heart
//===================================================

class EditHighlightCoverScreen extends StatefulWidget {
  const EditHighlightCoverScreen({
    super.key,
    required this.stories,
    required this.coverId,
  });

  final List<NubifyStory> stories;
  final String coverId;

  @override
  State<EditHighlightCoverScreen> createState() =>
      _EditHighlightCoverScreenState();
}

class _EditHighlightCoverScreenState extends State<EditHighlightCoverScreen> {
  static const Color _blue = Color(0xFF29B6F6);

  late String _coverId = widget.coverId;

  @override
  Widget build(BuildContext context) {
    NubifyStory? cover;
    for (final NubifyStory story in widget.stories) {
      if (story.storyId == _coverId) {
        cover = story;
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr('Edit cover'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, _coverId),
            child: Text(
              context.tr('Done'),
              style: const TextStyle(
                color: _blue,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: LayoutBuilder(
                builder: (context, constraints) => HeartHighlightCover(
                  story: cover,
                  size: (constraints.biggest.shortestSide - 48).clamp(120, 300),
                  ringColor: Theme.of(context).colorScheme.outline,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 118,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
              itemCount: widget.stories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final NubifyStory story = widget.stories[index];
                final bool chosen = story.storyId == _coverId;

                return GestureDetector(
                  onTap: () => setState(() => _coverId = story.storyId),
                  child: Container(
                    width: 54,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: chosen ? _blue : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: StoryArchivePreview(story: story),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

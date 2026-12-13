import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:video_player/video_player.dart';

import '../../models/feed/post.dart';
import '../../models/stories/story.dart';
import '../../services/stories/story_service.dart';
import 'story_viewer_screen.dart';
import '../../l10n/nubify_text.dart';

//===================================================
// STORY ARCHIVE SCREEN
//
// Like Instagram: a grid of every Story you shared,
// oldest at the top and the newest at the bottom (it
// opens at the bottom). A date badge marks the first
// Story of each day. Tap one to watch from there.
//===================================================

class StoryArchiveScreen extends StatefulWidget {
  const StoryArchiveScreen({super.key});

  @override
  State<StoryArchiveScreen> createState() => _StoryArchiveScreenState();
}

class _StoryArchiveScreenState extends State<StoryArchiveScreen> {
  static const Color _blue = Color(0xFF29B6F6);

  final StoryService _storyService = StoryService();
  final ScrollController _scroll = ScrollController();
  late final Stream<List<NubifyStory>> _archive =
      _storyService.watchMyStoryArchive();

  bool _jumpedToNewest = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _jumpToNewest() {
    if (_jumpedToNewest) {
      return;
    }
    _jumpedToNewest = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr('Story Archive'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: StreamBuilder<List<NubifyStory>>(
        stream: _archive,
        builder: (BuildContext context, AsyncSnapshot<List<NubifyStory>> snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: _blue),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Text(
                context.tr('Unable to load Story Archive.\n{error}', {
                  'error': '${snapshot.error}',
                }),
                textAlign: TextAlign.center,
              ),
            );
          }

          // Oldest first, like Instagram.
          final List<NubifyStory> stories =
              (snapshot.data ?? <NubifyStory>[]).reversed.toList();

          if (stories.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.archive_outlined, color: _blue, size: 58),
                    const SizedBox(height: 12),
                    Text(
                      context.tr('No archived Stories yet'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      context.tr('Stories you share will appear here.'),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }

          _jumpToNewest();

          return StoryArchiveGrid(
            stories: stories,
            controller: _scroll,
            onTap: (int index) {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => StoryViewerScreen(
                    stories: stories,
                    initialIndex: index,
                    allowExpiredStories: true,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

//===================================================
// THE GRID (also used to pick Stories for highlights)
//===================================================

class StoryArchiveGrid extends StatelessWidget {
  const StoryArchiveGrid({
    super.key,
    required this.stories,
    required this.onTap,
    this.controller,
    this.selectedIds,
    this.padding = const EdgeInsets.fromLTRB(1, 1, 1, 24),
  });

  /// Oldest first.
  final List<NubifyStory> stories;

  final void Function(int index) onTap;

  final ScrollController? controller;

  /// When set, each tile shows a tick box (picking mode).
  final Set<String>? selectedIds;

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      controller: controller,
      padding: padding,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 1.5,
        crossAxisSpacing: 1.5,
        childAspectRatio: 9 / 16,
      ),
      itemCount: stories.length,
      itemBuilder: (BuildContext context, int index) {
        final NubifyStory story = stories[index];
        final bool newDay =
            index == 0 || !_sameDay(stories[index - 1].createdAt, story.createdAt);

        return StoryArchiveTile(
          key: ValueKey<String>('archive-${story.storyId}'),
          story: story,
          showDate: newDay,
          selected: selectedIds?.contains(story.storyId),
          onTap: () => onTap(index),
        );
      },
    );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

//===================================================
// ONE STORY IN THE GRID
//===================================================

class StoryArchiveTile extends StatelessWidget {
  const StoryArchiveTile({
    super.key,
    required this.story,
    required this.onTap,
    this.showDate = false,
    this.selected,
  });

  final NubifyStory story;
  final VoidCallback onTap;

  /// Instagram-style day + month badge in the corner.
  final bool showDate;

  /// null: no tick box. true / false: picked or not.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final bool? picked = selected;

    return Material(
      color: Colors.black,
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            StoryArchivePreview(story: story),
            if (picked == true)
              ColoredBox(color: Colors.white.withValues(alpha: 0.28)),
            if (showDate)
              Positioned(
                top: 6,
                left: 6,
                child: StoryDateBadge(date: story.createdAt),
              ),
            if (picked != null)
              Positioned(
                top: 7,
                right: 7,
                child: _TickBox(picked: picked),
              ),
          ],
        ),
      ),
    );
  }
}

class _TickBox extends StatelessWidget {
  const _TickBox({required this.picked});

  final bool picked;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: picked ? const Color(0xFF29B6F6) : Colors.black26,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: Colors.white, width: 1.6),
      ),
      child: picked
          ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
          : null,
    );
  }
}

//===================================================
// DATE BADGE: "3" over "Oct", in the app's language
//===================================================

class StoryDateBadge extends StatelessWidget {
  const StoryDateBadge({super.key, required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final String language = Localizations.localeOf(context).languageCode;
    String month;
    try {
      month = DateFormat.MMM(language).format(date);
    } catch (_) {
      // Hausa and Yoruba have no month names in the date
      // library: English then.
      month = DateFormat.MMM('en').format(date);
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(7, 3, 7, 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(7),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Colors.black26, blurRadius: 4),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '${date.day}',
            style: const TextStyle(
              color: Colors.black,
              fontSize: 15,
              height: 1.05,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            month,
            style: const TextStyle(
              color: Colors.black87,
              fontSize: 10,
              height: 1.1,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

//===================================================
// ARCHIVE REAL STORY PREVIEW
//===================================================

class StoryArchivePreview
    extends StatelessWidget {
  const StoryArchivePreview({
    super.key,
    required this.story,
  });

  final NubifyStory story;

  @override
  Widget build(
      BuildContext context,
      ) {
    switch (story.type) {
    //============================
    // IMAGE STORY
    //============================

      case 'image':
        return _imagePreview(
          story.mediaUrl,
        );

    //============================
    // VIDEO STORY
    //============================

      case 'video':
        return _ArchiveVideoThumbnail(
          url:
          story.mediaUrl,
        );

    //============================
    // LAYOUT STORY
    //============================

      case 'layout':
        return _ArchiveLayoutThumbnail(
          story:
          story,
        );

    //============================
    // SHARED POST / REPOST
    //============================

      case 'postShare':
      case 'post_share':
      case 'videoShare':
      case 'video_share':
        return _ArchiveSharedPostThumbnail(
          postId:
          story.postId,

          backgroundColor:
          story.backgroundColor,
        );

    //============================
    // VOICE STORY
    //============================

      case 'voice':
        return Container(
          color:
          Color(
            story.backgroundColor,
          ),

          child:
          const Column(
            mainAxisAlignment:
            MainAxisAlignment.center,

            children:
            <Widget>[
              Icon(
                Icons.mic_rounded,
                color:
                Color(
                  0xFF29B6F6,
                ),
                size:
                26,
              ),

              SizedBox(
                height:
                8,
              ),

              Row(
                mainAxisAlignment:
                MainAxisAlignment.center,

                children:
                <Widget>[
                  _ArchiveWaveBar(
                    height:
                    10,
                  ),
                  _ArchiveWaveBar(
                    height:
                    18,
                  ),
                  _ArchiveWaveBar(
                    height:
                    13,
                  ),
                  _ArchiveWaveBar(
                    height:
                    22,
                  ),
                  _ArchiveWaveBar(
                    height:
                    15,
                  ),
                ],
              ),
            ],
          ),
        );

    //============================
    // POLL STORY
    //============================

      case 'poll':
        return _pollPreview();

    //============================
    // RESHARED STORY
    //============================

      case 'reshare':
        if (story.sourceMediaUrl
            .trim()
            .isNotEmpty) {
          if (story.sourceType ==
              'video') {
            return _ArchiveVideoThumbnail(
              url:
              story.sourceMediaUrl,
            );
          }

          return _imagePreview(
            story.sourceMediaUrl,
          );
        }

        return _textPreview(
          story.sourceText,
        );

    //============================
    // TEXT STORY
    //============================

      case 'text':
      default:
        return _textPreview(
          story.text,
        );
    }
  }

  //============================
  // IMAGE PREVIEW
  //============================

  Widget _imagePreview(
      String url,
      ) {
    if (url.trim().isEmpty) {
      return _textPreview(
        story.text,
      );
    }

    return Image(
      image: CachedNetworkImageProvider(url),

      width:
      double.infinity,

      height:
      double.infinity,

      fit:
      BoxFit.cover,

      loadingBuilder:
          (
          BuildContext context,
          Widget child,
          ImageChunkEvent? loadingProgress,
          ) {
        if (loadingProgress ==
            null) {
          return child;
        }

        return Container(
          color:
          Colors.black,

          alignment:
          Alignment.center,

          child:
          const SizedBox(
            width:
            16,
            height:
            16,
            child:
            CircularProgressIndicator(
              strokeWidth:
              2,
              color:
              Color(
                0xFF29B6F6,
              ),
            ),
          ),
        );
      },

      errorBuilder:
          (
          BuildContext context,
          Object error,
          StackTrace? stackTrace,
          ) {
        return _textPreview(
          story.text,
        );
      },
    );
  }

  //============================
  // TEXT PREVIEW
  //============================

  Widget _textPreview(
      String text,
      ) {
    return Container(
      color:
      Color(
        story.backgroundColor,
      ),

      padding:
      const EdgeInsets.all(
        6,
      ),

      alignment:
      Alignment.center,

      child:
      Text(
        text.trim().isEmpty
            ? NubifyText.tr('Story')
            : text.trim(),

        maxLines:
        7,

        overflow:
        TextOverflow.ellipsis,

        textAlign:
        TextAlign.center,

        style:
        TextStyle(
          color:
          Color(
            story.textColor,
          ),

          fontSize:
          12,

          fontWeight:
          FontWeight.bold,
        ),
      ),
    );
  }

  //============================
  // POLL PREVIEW
  //============================

  Widget _pollPreview() {
    final String question =
        story.poll
            ?.question
            .trim() ??
            '';

    return Container(
      color:
      Color(
        story.backgroundColor,
      ),

      padding:
      const EdgeInsets.all(
        6,
      ),

      child:
      Column(
        mainAxisAlignment:
        MainAxisAlignment.center,

        children:
        <Widget>[
          Text(
            question.isEmpty
                ? NubifyText.tr('Poll')
                : question,

            maxLines:
            2,

            overflow:
            TextOverflow.ellipsis,

            textAlign:
            TextAlign.center,

            style:
            const TextStyle(
              color:
              Colors.white,

              fontSize:
              11,

              fontWeight:
              FontWeight.bold,
            ),
          ),

          const SizedBox(
            height:
            6,
          ),

          _pollBar(),

          const SizedBox(
            height:
            4,
          ),

          _pollBar(),
        ],
      ),
    );
  }

  Widget _pollBar() {
    return Container(
      height:
      9,

      decoration:
      BoxDecoration(
        color:
        Colors.white12,

        borderRadius:
        BorderRadius.circular(
          6,
        ),
      ),
    );
  }
}

//===================================================
// ARCHIVE VIDEO THUMBNAIL
//===================================================

class _ArchiveVideoThumbnail
    extends StatefulWidget {
  const _ArchiveVideoThumbnail({
    required this.url,
  });

  final String url;

  @override
  State<_ArchiveVideoThumbnail>
  createState() =>
      _ArchiveVideoThumbnailState();
}

class _ArchiveVideoThumbnailState
    extends State<
        _ArchiveVideoThumbnail> {
  VideoPlayerController?
  _controller;

  bool _ready =
  false;

  @override
  void initState() {
    super.initState();

    _initialize();
  }

  Future<void> _initialize() async {
    final String url =
    widget.url.trim();

    if (url.isEmpty) {
      return;
    }

    try {
      final VideoPlayerController controller =
      VideoPlayerController.networkUrl(
        Uri.parse(
          url,
        ),

        videoPlayerOptions:
        VideoPlayerOptions(
          mixWithOthers:
          true,
        ),
      );

      await controller.initialize();

      //============================
      // THUMBNAIL MUST BE SILENT
      //============================

      await controller.setVolume(
        0.0,
      );

      //============================
      // MOVE SLIGHTLY INTO VIDEO
      // SO WE GET A REAL FRAME
      // INSTEAD OF A BLACK FIRST FRAME
      //============================

      if (controller
          .value
          .duration
          .inMilliseconds >
          300) {
        await controller.seekTo(
          const Duration(
            milliseconds:
            200,
          ),
        );
      }

      await controller.pause();

      if (!mounted) {
        await controller.dispose();

        return;
      }

      setState(() {
        _controller =
            controller;

        _ready =
        true;
      });
    } catch (_) {}
  }

  @override
  Widget build(
      BuildContext context,
      ) {
    final VideoPlayerController? controller =
        _controller;

    if (!_ready ||
        controller ==
            null) {
      return Container(
        color:
        Colors.black,

        alignment:
        Alignment.center,

        child:
        const SizedBox(
          width:
          16,

          height:
          16,

          child:
          CircularProgressIndicator(
            strokeWidth:
            2,

            color:
            Color(
              0xFF29B6F6,
            ),
          ),
        ),
      );
    }

    return Stack(
      fit:
      StackFit.expand,

      children:
      <Widget>[
        FittedBox(
          fit:
          BoxFit.cover,

          child:
          SizedBox(
            width:
            controller
                .value
                .size
                .width,

            height:
            controller
                .value
                .size
                .height,

            child:
            VideoPlayer(
              controller,
            ),
          ),
        ),

        const Center(
          child:
          Icon(
            Icons
                .play_circle_fill_rounded,

            color:
            Colors.white,

            size:
            24,
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _controller?.dispose();

    super.dispose();
  }
}

//===================================================
// ARCHIVE LAYOUT THUMBNAIL
//===================================================

class _ArchiveLayoutThumbnail
    extends StatelessWidget {
  const _ArchiveLayoutThumbnail({
    required this.story,
  });

  final NubifyStory story;

  @override
  Widget build(
      BuildContext context,
      ) {
    final List<String> urls =
    story.mediaUrls
        .map(
          (
          String url,
          ) =>
          url.trim(),
    )
        .where(
          (
          String url,
          ) =>
      url.isNotEmpty,
    )
        .take(
      4,
    )
        .toList();

    if (urls.isEmpty) {
      return Container(
        color:
        Color(
          story.backgroundColor,
        ),
      );
    }

    return GridView.builder(
      physics:
      const NeverScrollableScrollPhysics(),

      padding:
      EdgeInsets.zero,

      gridDelegate:
      const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount:
        2,
      ),

      itemCount:
      urls.length,

      itemBuilder:
          (
          BuildContext context,
          int index,
          ) {
        return Image(
          image: CachedNetworkImageProvider(urls[index]),

          fit:
          BoxFit.cover,
        );
      },
    );
  }
}

//===================================================
// ARCHIVE SHARED POST THUMBNAIL
//===================================================

class _ArchiveSharedPostThumbnail
    extends StatefulWidget {
  const _ArchiveSharedPostThumbnail({
    required this.postId,
    required this.backgroundColor,
  });

  final String postId;

  final int backgroundColor;

  @override
  State<_ArchiveSharedPostThumbnail>
  createState() =>
      _ArchiveSharedPostThumbnailState();
}

class _ArchiveSharedPostThumbnailState
    extends State<
        _ArchiveSharedPostThumbnail> {
  late Future<_ArchivePostPreview?>
  _future;

  @override
  void initState() {
    super.initState();

    _future =
        _loadPreview();
  }

  Future<_ArchivePostPreview?>
  _loadPreview() async {
    String currentPostId =
    widget.postId.trim();

    String displayName =
        '';

    String previewText =
        '';

    final Set<String> visited =
    <String>{};

    //============================
    // FOLLOW REPOST CHAIN
    // UNTIL REAL MEDIA IS FOUND
    //============================

    for (
    int depth = 0;
    depth < 6;
    depth++
    ) {
      if (currentPostId.isEmpty ||
          visited.contains(
            currentPostId,
          )) {
        break;
      }

      visited.add(
        currentPostId,
      );

      final DocumentSnapshot<
          Map<String, dynamic>>
      snapshot =
      await FirebaseFirestore
          .instance
          .collection(
        'posts',
      )
          .doc(
        currentPostId,
      )
          .get();

      if (!snapshot.exists ||
          snapshot.data() ==
              null) {
        break;
      }

      final Post post =
      Post.fromFirestore(
        snapshot,
      );

      if (displayName.isEmpty) {
        displayName =
        post.fullName
            .trim()
            .isNotEmpty
            ? post.fullName.trim()
            : post.username.trim();
      }

      final String currentText =
      post.repostText
          .trim()
          .isNotEmpty
          ? post.repostText.trim()
          : post.caption.trim();

      if (previewText.isEmpty &&
          currentText.isNotEmpty) {
        previewText =
            currentText;
      }

      //============================
      // FOUND REAL MEDIA
      //============================

      if (post.media.isNotEmpty) {
        return _ArchivePostPreview(
          name:
          displayName,

          text:
          previewText,

          media:
          post.media.first,
        );
      }

      //============================
      // FOLLOW DIRECT PARENT
      //============================

      if (post.isRepost &&
          post.sourcePostId
              .trim()
              .isNotEmpty &&
          post.sourcePostId
              .trim() !=
              currentPostId) {
        currentPostId =
            post.sourcePostId.trim();

        continue;
      }

      break;
    }

    if (displayName.isEmpty &&
        previewText.isEmpty) {
      return null;
    }

    return _ArchivePostPreview(
      name:
      displayName,

      text:
      previewText,
    );
  }

  @override
  Widget build(
      BuildContext context,
      ) {
    return FutureBuilder<
        _ArchivePostPreview?>(
      future:
      _future,

      builder:
          (
          BuildContext context,
          AsyncSnapshot<
              _ArchivePostPreview?>
          snapshot,
          ) {
        if (snapshot.connectionState !=
            ConnectionState.done) {
          return _loadingBox();
        }

        final _ArchivePostPreview? preview =
            snapshot.data;

        if (preview ==
            null) {
          return Container(
            color:
            Color(
              widget.backgroundColor,
            ),
          );
        }

        final PostMedia? media =
            preview.media;

        if (media !=
            null) {
          if (media.isVideo) {
            return _ArchiveVideoThumbnail(
              url:
              media.url,
            );
          }

          return Stack(
            fit:
            StackFit.expand,

            children:
            <Widget>[
              Image(
                image: CachedNetworkImageProvider(media.url),

                fit:
                BoxFit.cover,
              ),

              if (preview.text
                  .trim()
                  .isNotEmpty)
                Align(
                  alignment:
                  Alignment.bottomCenter,

                  child:
                  Container(
                    width:
                    double.infinity,

                    padding:
                    const EdgeInsets.all(
                      4,
                    ),

                    color:
                    Colors.black54,

                    child:
                    Text(
                      preview.text,

                      maxLines:
                      2,

                      overflow:
                      TextOverflow.ellipsis,

                      style:
                      const TextStyle(
                        color:
                        Colors.white,

                        fontSize:
                        7,

                        fontWeight:
                        FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        return Container(
          color:
          Color(
            widget.backgroundColor,
          ),

          padding:
          const EdgeInsets.all(
            6,
          ),

          alignment:
          Alignment.center,

          child:
          Column(
            mainAxisSize:
            MainAxisSize.min,

            children:
            <Widget>[
              if (preview.name
                  .trim()
                  .isNotEmpty)
                Text(
                  preview.name,

                  maxLines:
                  1,

                  overflow:
                  TextOverflow.ellipsis,

                  style:
                  const TextStyle(
                    color:
                    Color(
                      0xFF29B6F6,
                    ),

                    fontSize:
                    8,

                    fontWeight:
                    FontWeight.bold,
                  ),
                ),

              const SizedBox(
                height:
                4,
              ),

              Text(
                preview.text,

                maxLines:
                5,

                overflow:
                TextOverflow.ellipsis,

                textAlign:
                TextAlign.center,

                style:
                const TextStyle(
                  color:
                  Colors.white,

                  fontSize:
                  8,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _loadingBox() {
    return Container(
      color:
      Color(
        widget.backgroundColor,
      ),

      alignment:
      Alignment.center,

      child:
      const SizedBox(
        width:
        16,

        height:
        16,

        child:
        CircularProgressIndicator(
          strokeWidth:
          2,

          color:
          Color(
            0xFF29B6F6,
          ),
        ),
      ),
    );
  }
}

//===================================================
// ARCHIVE POST PREVIEW DATA
//===================================================

class _ArchivePostPreview {
  const _ArchivePostPreview({
    required this.name,
    required this.text,
    this.media,
  });

  final String name;

  final String text;

  final PostMedia? media;
}

//===================================================
// ARCHIVE VOICE WAVE BAR
//===================================================

class _ArchiveWaveBar
    extends StatelessWidget {
  const _ArchiveWaveBar({
    required this.height,
  });

  final double height;

  @override
  Widget build(
      BuildContext context,
      ) {
    return Container(
      width:
      3,

      height:
      height,

      margin:
      const EdgeInsets.symmetric(
        horizontal:
        1.5,
      ),

      decoration:
      BoxDecoration(
        color:
        const Color(
          0xFF29B6F6,
        ),

        borderRadius:
        BorderRadius.circular(
          4,
        ),
      ),
    );
  }
}
import 'package:flutter/material.dart';

import '../../models/stories/story.dart';
import '../../screens/stories/story_archive_screen.dart';
import 'story_drawing_canvas.dart';

//===================================================
// STORY STILL
//
// A story exactly as it looks, frozen: background or photo
// (or video / layout / poll thumbnail), its text where it
// was placed, the drawing and the sticker. Drawn at phone
// size and shrunk to fit, so everything keeps its place
// and proportions. Used for story cards in chat.
//===================================================

class StoryStill extends StatelessWidget {
  const StoryStill({super.key, required this.story});

  final NubifyStory story;

  /// The size a story is laid out at before shrinking.
  static const Size virtualSize = Size(360, 640);

  bool get _isTextStory =>
      story.type == 'text' ||
      !<String>{
        'image',
        'video',
        'voice',
        'layout',
        'poll',
        'reshare',
        'postShare',
        'post_share',
        'videoShare',
        'video_share',
      }.contains(story.type);

  bool get _isSharedPost => <String>{
    'postShare',
    'post_share',
    'videoShare',
    'video_share',
  }.contains(story.type);

  @override
  Widget build(BuildContext context) {
    final bool textOverlay =
        !_isTextStory && !_isSharedPost && story.text.trim().isNotEmpty;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // The base: a text story at full size; anything with
        // media uses the archive's thumbnail.
        if (_isTextStory)
          _phoneSized(StoryTextContent(story: story))
        else
          StoryArchivePreview(story: story),

        if (story.drawings.isNotEmpty ||
            textOverlay ||
            story.sticker.trim().isNotEmpty)
          _phoneSized(
            Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (story.drawings.isNotEmpty)
                  Positioned.fill(
                    child: StoryDrawingCanvas(strokes: story.drawings),
                  ),
                if (textOverlay) StoryTextOverlay(story: story),
                if (story.sticker.trim().isNotEmpty)
                  StoryStickerOverlay(story: story),
              ],
            ),
          ),
      ],
    );
  }

  Widget _phoneSized(Widget child) {
    return IgnorePointer(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: virtualSize.width,
          height: virtualSize.height,
          child: child,
        ),
      ),
    );
  }
}

//===================================================
// A TEXT STORY (background + centred text)
//===================================================

class StoryTextContent extends StatelessWidget {
  const StoryTextContent({super.key, required this.story});

  final NubifyStory story;

  @override
  Widget build(BuildContext context) {
    TextAlign align = TextAlign.center;
    if (story.textAlign == 'left') {
      align = TextAlign.left;
    } else if (story.textAlign == 'right') {
      align = TextAlign.right;
    }

    return Container(
      color: Color(story.backgroundColor),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Text(
        story.text,
        textAlign: align,
        style: TextStyle(
          color: Color(story.textColor),
          fontSize: story.textSize,
          fontWeight: story.textStyle == 'bold'
              ? FontWeight.w800
              : FontWeight.w500,
          fontStyle: story.textStyle == 'italic'
              ? FontStyle.italic
              : FontStyle.normal,
          fontFamily: story.textStyle == 'mono' ? 'monospace' : null,
        ),
      ),
    );
  }
}

//===================================================
// TEXT PLACED ON A PHOTO / VIDEO STORY
//===================================================

class StoryTextOverlay extends StatelessWidget {
  const StoryTextOverlay({super.key, required this.story});

  final NubifyStory story;

  TextAlign get _alignment {
    if (story.textAlign == 'left') {
      return TextAlign.left;
    }
    if (story.textAlign == 'right') {
      return TextAlign.right;
    }
    return TextAlign.center;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned(
              left: (story.textX * constraints.maxWidth)
                  .clamp(0.0, constraints.maxWidth)
                  .toDouble(),
              top: (story.textY * constraints.maxHeight)
                  .clamp(0.0, constraints.maxHeight)
                  .toDouble(),
              child: FractionalTranslation(
                translation: const Offset(-0.5, -0.5),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.84,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      story.text.trim(),
                      textAlign: _alignment,
                      style: TextStyle(
                        color: Color(story.textColor),
                        fontSize: story.textSize.clamp(18.0, 72.0),
                        fontWeight: story.textStyle == 'bold'
                            ? FontWeight.w800
                            : FontWeight.w500,
                        fontStyle: story.textStyle == 'italic'
                            ? FontStyle.italic
                            : FontStyle.normal,
                        fontFamily: story.textStyle == 'mono'
                            ? 'monospace'
                            : null,
                        shadows: const <Shadow>[
                          Shadow(color: Colors.black54, blurRadius: 6),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

//===================================================
// THE STORY'S STICKER (emoji)
//===================================================

class StoryStickerOverlay extends StatelessWidget {
  const StoryStickerOverlay({super.key, required this.story});

  final NubifyStory story;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned(
              left: (story.stickerX * constraints.maxWidth)
                  .clamp(0.0, constraints.maxWidth)
                  .toDouble(),
              top: (story.stickerY * constraints.maxHeight)
                  .clamp(0.0, constraints.maxHeight)
                  .toDouble(),
              child: Transform.translate(
                offset: Offset(
                  -story.stickerSize * 0.55,
                  -story.stickerSize * 0.55,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    story.sticker,
                    style: TextStyle(fontSize: story.stickerSize, height: 1),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

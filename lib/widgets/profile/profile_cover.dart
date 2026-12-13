import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/nubify_text.dart';

//===================================================
// PROFILE COVER PHOTO
//
// The wide picture at the top of a profile. With no photo
// of their own, everyone gets a calm gradient in their
// faculty's colour. A new photo shows straight away while
// it uploads.
//===================================================

const Color _nubifyBlue = Color(0xFF29B6F6);

class ProfileCover extends StatelessWidget {
  const ProfileCover({
    super.key,
    required this.coverUrl,
    required this.accent,
    this.pending,
    this.fadeTo,
    this.busy = false,
    this.topShade = true,
    this.focus = Alignment.center,
  });

  /// The saved cover ('' for none).
  final String coverUrl;

  /// A picture still uploading (shown instead of [coverUrl]).
  final Uint8List? pending;

  /// The faculty colour, for the default cover.
  final Color accent;

  /// The page colour the bottom of the cover melts into.
  final Color? fadeTo;

  final bool busy;

  /// A soft dark band at the top so the status bar and the
  /// buttons stay readable on bright photos.
  final bool topShade;

  /// The part of the photo to keep in view (set by dragging).
  final Alignment focus;

  bool get hasPhoto => pending != null || coverUrl.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = pending;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ProfileCoverBackdrop(accent: accent),
        if (bytes != null)
          Image.memory(
            bytes,
            fit: BoxFit.cover,
            alignment: focus,
            gaplessPlayback: true,
          )
        else if (coverUrl.trim().isNotEmpty)
          Image(
            image: CachedNetworkImageProvider(coverUrl.trim()),
            fit: BoxFit.cover,
            alignment: focus,
            gaplessPlayback: true,
            // Fade in over the gradient instead of popping in.
            frameBuilder: (
              BuildContext context,
              Widget child,
              int? frame,
              bool wasSynchronouslyLoaded,
            ) {
              if (wasSynchronouslyLoaded) {
                return child;
              }
              return AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOut,
                child: child,
              );
            },
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        if (topShade)
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: <double>[0, 0.42],
                  colors: <Color>[Color(0x73000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
        if (fadeTo != null)
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  // Melts fully into the page: no edge line.
                  stops: const <double>[0.5, 0.82, 1],
                  colors: <Color>[
                    fadeTo!.withValues(alpha: 0),
                    fadeTo!.withValues(alpha: 0.7),
                    fadeTo!,
                  ],
                ),
              ),
            ),
          ),
        if (busy)
          const ColoredBox(
            color: Color(0x40000000),
            child: Center(
              child: SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.6,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The default cover: a deep gradient in the faculty colour
/// with a few soft rings.
class ProfileCoverBackdrop extends StatelessWidget {
  const ProfileCoverBackdrop({super.key, required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color.lerp(accent, const Color(0xFF0A1626), 0.30)!,
            Color.lerp(_nubifyBlue, const Color(0xFF0A1626), 0.45)!,
            const Color(0xFF0B1424),
          ],
          stops: const <double>[0, 0.55, 1],
        ),
      ),
      // Clipped: the rings must not spill past the cover.
      child: ClipRect(
        child: CustomPaint(painter: _CoverRingsPainter(accent)),
      ),
    );
  }
}

class _CoverRingsPainter extends CustomPainter {
  _CoverRingsPainter(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final double unit = math.max(size.width, size.height);

    // A soft glow, top right.
    canvas.drawCircle(
      Offset(size.width * 0.86, size.height * 0.18),
      unit * 0.34,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(
          Rect.fromCircle(
            center: Offset(size.width * 0.86, size.height * 0.18),
            radius: unit * 0.34,
          ),
        ),
    );

    // Thin rings.
    final Paint ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final List<(double, double, double, double)> rings =
        <(double, double, double, double)>[
          (0.86, 0.18, 0.16, 0.18),
          (0.86, 0.18, 0.27, 0.11),
          (0.86, 0.18, 0.40, 0.07),
          (0.08, 1.05, 0.22, 0.10),
        ];
    for (final (double x, double y, double r, double a) in rings) {
      ring.color = Colors.white.withValues(alpha: a);
      canvas.drawCircle(Offset(size.width * x, size.height * y), unit * r, ring);
    }

    // A wash of the faculty colour, bottom left.
    canvas.drawCircle(
      Offset(size.width * 0.12, size.height * 0.95),
      unit * 0.30,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            accent.withValues(alpha: 0.35),
            accent.withValues(alpha: 0),
          ],
        ).createShader(
          Rect.fromCircle(
            center: Offset(size.width * 0.12, size.height * 0.95),
            radius: unit * 0.30,
          ),
        ),
    );
  }

  @override
  bool shouldRepaint(_CoverRingsPainter oldDelegate) =>
      oldDelegate.accent != accent;
}

/// "Add cover photo" / camera button that sits on the cover.
class ProfileCoverEditButton extends StatelessWidget {
  const ProfileCoverEditButton({
    super.key,
    required this.hasCover,
    required this.onTap,
    this.busy = false,
  });

  final bool hasCover;

  final VoidCallback onTap;

  final bool busy;

  @override
  Widget build(BuildContext context) {
    final String label = hasCover
        ? context.tr('Edit cover')
        : context.tr('Add cover photo');
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.black.withValues(alpha: 0.46),
        shape: StadiumBorder(
          side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.photo_camera_outlined,
                  size: 16,
                  color: Colors.white,
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What to do with the cover: 'pick', 'adjust', 'remove' or null.
Future<String?> showProfileCoverOptions(
  BuildContext context, {
  required bool hasCover,
}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                context.tr('Cover photo'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                context.tr('A wide photo looks best. Everyone who visits your profile can see it.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
              ),
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_library_outlined,
                color: _nubifyBlue,
              ),
              title: Text(
                hasCover
                    ? context.tr('Change cover photo')
                    : context.tr('Choose cover photo'),
              ),
              onTap: () => Navigator.pop(sheetContext, 'pick'),
            ),
            if (hasCover)
              ListTile(
                leading: const Icon(Icons.open_with_rounded, color: _nubifyBlue),
                title: Text(context.tr('Reposition cover photo')),
                onTap: () => Navigator.pop(sheetContext, 'adjust'),
              ),
            if (hasCover)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.redAccent,
                ),
                title: Text(
                  context.tr('Remove cover photo'),
                  style: const TextStyle(color: Colors.redAccent),
                ),
                onTap: () => Navigator.pop(sheetContext, 'remove'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// A picture from the gallery, sized for a fast upload.
typedef PickedCover = ({Uint8List bytes, String contentType});

Future<PickedCover?> pickCoverImage() async {
  final XFile? file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 2000,
    maxHeight: 2000,
    imageQuality: 85,
  );
  if (file == null) {
    return null;
  }
  final Uint8List bytes = await file.readAsBytes();
  final String name = file.name.toLowerCase();
  final String type = (file.mimeType ?? '').startsWith('image/')
      ? file.mimeType!
      : name.endsWith('.png')
      ? 'image/png'
      : name.endsWith('.webp')
      ? 'image/webp'
      : 'image/jpeg';
  return (bytes: bytes, contentType: type);
}

/// The cover on its own, full screen (pinch to zoom).
Future<void> showProfileCoverViewer(
  BuildContext context, {
  required ImageProvider image,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.tr('Close'),
    barrierColor: Colors.black.withValues(alpha: 0.94),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (BuildContext dialogContext, _, _) {
      return SafeArea(
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: InteractiveViewer(
                maxScale: 4,
                child: Center(child: Image(image: image, fit: BoxFit.contain)),
              ),
            ),
            Positioned(
              top: 6,
              right: 6,
              child: IconButton(
                tooltip: context.tr('Close'),
                onPressed: () => Navigator.pop(dialogContext),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ),
          ],
        ),
      );
    },
    transitionBuilder: (_, Animation<double> animation, _, Widget child) {
      return FadeTransition(opacity: animation, child: child);
    },
  );
}

/// The saved focus of a cover (the part kept in view).
Alignment coverFocusFrom(Map<String, dynamic> data) {
  double read(dynamic value) =>
      value is num ? value.toDouble().clamp(-1.0, 1.0) : 0.0;
  return Alignment(read(data['coverFocusX']), read(data['coverFocusY']));
}

//===================================================
// REPOSITION COVER
//
// The cover exactly as the profile shows it (same width
// and height, the fade at the bottom and where the profile
// photo sits); drag the photo to choose what people see.
// Returns the new focus, or null when cancelled.
//===================================================

Future<Alignment?> showCoverPositionEditor(
  BuildContext context, {
  required ImageProvider image,
  Alignment initial = Alignment.center,
}) {
  return Navigator.of(context).push<Alignment>(
    MaterialPageRoute<Alignment>(
      fullscreenDialog: true,
      builder: (_) => _CoverPositionEditor(image: image, initial: initial),
    ),
  );
}

class _CoverPositionEditor extends StatefulWidget {
  const _CoverPositionEditor({required this.image, required this.initial});

  final ImageProvider image;

  final Alignment initial;

  @override
  State<_CoverPositionEditor> createState() => _CoverPositionEditorState();
}

class _CoverPositionEditorState extends State<_CoverPositionEditor> {
  late Alignment _focus = widget.initial;

  Size? _imageSize;

  ImageStream? _stream;

  ImageStreamListener? _listener;

  bool _dragging = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ImageStream stream = widget.image.resolve(
      createLocalImageConfiguration(context),
    );
    if (_stream?.key == stream.key) {
      return;
    }
    _stopListening();
    _listener = ImageStreamListener((ImageInfo info, bool _) {
      if (mounted) {
        setState(() {
          _imageSize = Size(
            info.image.width.toDouble(),
            info.image.height.toDouble(),
          );
        });
      }
    });
    _stream = stream..addListener(_listener!);
  }

  void _stopListening() {
    final ImageStreamListener? listener = _listener;
    if (listener != null) {
      _stream?.removeListener(listener);
    }
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  void _move(Offset delta, Size frame) {
    final Size? picture = _imageSize;
    if (picture == null || picture.isEmpty) {
      return;
    }
    // How much of the photo is hidden on each axis (cover fit).
    final double scale = math.max(
      frame.width / picture.width,
      frame.height / picture.height,
    );
    final double hiddenX = picture.width * scale - frame.width;
    final double hiddenY = picture.height * scale - frame.height;
    double x = _focus.x;
    double y = _focus.y;
    if (hiddenX > 0.5) {
      x = (x - delta.dx * 2 / hiddenX).clamp(-1.0, 1.0);
    }
    if (hiddenY > 0.5) {
      y = (y - delta.dy * 2 / hiddenY).clamp(-1.0, 1.0);
    }
    setState(() => _focus = Alignment(x, y));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color page = theme.scaffoldBackgroundColor;
    final MediaQueryData media = MediaQuery.of(context);
    // Same size as on the profile: full width, 150 below the
    // status bar.
    final Size frame = Size(media.size.width, media.padding.top + 150);

    return Scaffold(
      backgroundColor: page,
      appBar: AppBar(
        backgroundColor: page,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: context.tr('Cancel'),
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close_rounded),
        ),
        title: Text(
          context.tr('Reposition cover photo'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
            child: Text(
              context.tr('Drag the photo to choose what people see.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade500, fontSize: 14),
            ),
          ),
          GestureDetector(
            onPanStart: (_) => setState(() => _dragging = true),
            onPanUpdate: (DragUpdateDetails details) =>
                _move(details.delta, frame),
            onPanEnd: (_) => setState(() => _dragging = false),
            onPanCancel: () => setState(() => _dragging = false),
            child: SizedBox(
              width: frame.width,
              height: frame.height + 58,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: frame.height,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        const ProfileCoverBackdrop(accent: _nubifyBlue),
                        Image(
                          image: widget.image,
                          fit: BoxFit.cover,
                          alignment: _focus,
                          gaplessPlayback: true,
                        ),
                        // The fade the profile adds at the bottom.
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const <double>[0.5, 0.82, 1],
                                colors: <Color>[
                                  page.withValues(alpha: 0),
                                  page.withValues(alpha: 0.7),
                                  page,
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Thirds grid while dragging.
                        IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: _dragging ? 1 : 0,
                            duration: const Duration(milliseconds: 160),
                            child: CustomPaint(painter: _ThirdsPainter()),
                          ),
                        ),
                        // The cover's top and bottom edges.
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.symmetric(
                                horizontal: BorderSide(
                                  color: theme.colorScheme.onSurface.withValues(
                                    alpha: 0.18,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        // "Drag to reposition" hint.
                        IgnorePointer(
                          child: Center(
                            child: AnimatedOpacity(
                              opacity: _dragging ? 0 : 1,
                              duration: const Duration(milliseconds: 160),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.5),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    const Icon(
                                      Icons.open_with_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      context.tr('Drag to reposition'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Where the profile photo sits.
                  Positioned(
                    left: 16,
                    top: frame.height - 46,
                    child: IgnorePointer(
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          color: page,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.18,
                            ),
                          ),
                        ),
                        child: Icon(
                          Icons.person_rounded,
                          size: 44,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
            child: Text(
              context.tr('This is how your cover will look on your profile.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade500, fontSize: 12.5),
            ),
          ),
          const Spacer(),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, _focus),
                style: FilledButton.styleFrom(
                  backgroundColor: _nubifyBlue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                child: Text(context.tr('Save')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThirdsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint line = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = 0.8;
    for (int i = 1; i < 3; i++) {
      final double x = size.width * i / 3;
      final double y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_ThirdsPainter oldDelegate) => false;
}

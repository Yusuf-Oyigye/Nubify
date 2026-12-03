import 'dart:math' as math;
import 'dart:typed_data';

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

  bool get hasPhoto => pending != null || coverUrl.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = pending;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ProfileCoverBackdrop(accent: accent),
        if (bytes != null)
          Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
        else if (coverUrl.trim().isNotEmpty)
          Image.network(
            coverUrl.trim(),
            fit: BoxFit.cover,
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

/// What to do with the cover: 'pick', 'remove' or null.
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

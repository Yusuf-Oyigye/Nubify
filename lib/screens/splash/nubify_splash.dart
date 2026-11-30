import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

//===================================================
// NUBIFY SPLASH SCREEN
//
// Shown once each time the app opens, on top of the app
// while it starts underneath (so it adds no waiting):
// - the NUB campus photo with a slow cinematic zoom,
// - the Nubify pyramid floating gently, with the chat,
//   heart and group icons orbiting it like planets,
// - "Nubify", "Campus Social", "Powered by Digitaldoc"
//   and a moving bar on a warm sand panel,
// then everything fades into the app.
//===================================================

class NubifySplashGate extends StatefulWidget {
  const NubifySplashGate({super.key, required this.child});

  /// The app, starting underneath.
  final Widget child;

  @override
  State<NubifySplashGate> createState() => _NubifySplashGateState();
}

class _NubifySplashGateState extends State<NubifySplashGate> {
  bool _done = false;

  // The app starts loading underneath once the opening
  // animation has played, so its first heavy build never
  // makes the animation stutter. It still has over two
  // seconds to load before the splash fades.
  bool _appStarted = false;
  Timer? _safety;

  @override
  void initState() {
    super.initState();
    _safety = Timer(const Duration(milliseconds: 2500), _startApp);
  }

  @override
  void dispose() {
    _safety?.cancel();
    super.dispose();
  }

  void _startApp() {
    _safety?.cancel();
    if (mounted && !_appStarted) {
      setState(() => _appStarted = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (_appStarted) widget.child,
          if (!_done)
            AbsorbPointer(
              child: NubifySplash(
                onAppCanStart: _startApp,
                onFinished: () {
                  _startApp();
                  if (mounted) {
                    setState(() => _done = true);
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

//===================================================
// COLOURS (warm sand like the campus buildings, deep
// navy like the logo, bronze for the small details)
//===================================================

class _SplashColors {
  static const Color sand = Color(0xFFF4ECDF);
  static const Color sandDeep = Color(0xFFEADCC6);
  static const Color navy = Color(0xFF0D2A57);
  static const Color navySoft = Color(0xFF1F4A8A);
  static const Color bronze = Color(0xFF8C6A3E);
  static const Color ink = Color(0xFF5F574C);
  static const Color track = Color(0xFFD9CBB3);
}

class NubifySplash extends StatefulWidget {
  const NubifySplash({
    super.key,
    required this.onFinished,
    this.onAppCanStart,
  });

  final VoidCallback onFinished;

  /// Called once the opening animation has played.
  final VoidCallback? onAppCanStart;

  /// How long the splash shows before fading out.
  static const Duration showFor = Duration(milliseconds: 3400);
  static const Duration fadeOut = Duration(milliseconds: 550);

  @override
  State<NubifySplash> createState() => _NubifySplashState();
}

class _NubifySplashState extends State<NubifySplash>
    with TickerProviderStateMixin {
  static const AssetImage _campus = AssetImage(
    'assets/images/nub_campus_splash.jpg',
  );
  static const AssetImage _pyramid = AssetImage(
    'assets/images/splash_pyramid.png',
  );

  late final AnimationController _timeline = AnimationController(
    vsync: this,
    duration: NubifySplash.showFor,
  );

  // Endless: the orbit and the gentle float.
  late final AnimationController _orbit = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );

  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: NubifySplash.fadeOut,
  );

  bool _started = false;
  bool _calm = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    _calm = MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    // Start once the photo is ready (or after a moment,
    // whatever comes first), so it never pops in.
    bool begun = false;
    void begin() {
      if (begun || !mounted) {
        return;
      }
      begun = true;
      _run();
    }

    precacheImage(_campus, context).whenComplete(begin);
    precacheImage(_pyramid, context);
    Timer(const Duration(milliseconds: 600), begin);
  }

  Future<void> _run() async {
    if (_calm) {
      // Reduced motion: no zoom, no orbit, a short show.
      _timeline.value = 1;
      widget.onAppCanStart?.call();
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    } else {
      bool told = false;
      void tellWhenOpened() {
        if (!told && _timeline.value >= 0.27) {
          told = true;
          _timeline.removeListener(tellWhenOpened);
          widget.onAppCanStart?.call();
        }
      }

      _timeline.addListener(tellWhenOpened);
      unawaited(_orbit.repeat());
      await _timeline.forward().orCancel.catchError((Object _) {});
    }
    if (!mounted) {
      return;
    }
    await _exit.forward().orCancel.catchError((Object _) {});
    if (mounted) {
      widget.onFinished();
    }
  }

  @override
  void dispose() {
    _timeline.dispose();
    _orbit.dispose();
    _exit.dispose();
    super.dispose();
  }

  // Part of the timeline from [start] to [end] (0..1), eased.
  double _part(double start, double end, [Curve curve = Curves.easeOutCubic]) {
    final double t = ((_timeline.value - start) / (end - start)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: _SplashColors.sand,
      ),
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[_timeline, _orbit, _exit]),
        builder: (BuildContext context, _) {
          final double exit = Curves.easeInCubic.transform(_exit.value);

          return Opacity(
            opacity: 1 - exit,
            child: Transform.scale(
              scale: 1 + exit * 0.06,
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) =>
                    _scene(box.biggest),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _scene(Size size) {
    final double photoHeight = size.height * 0.66;
    final double panelTop = photoHeight - 34;

    final double photoIn = _part(0, 0.32);
    final double zoom = 1.14 - 0.14 * _part(0, 1, Curves.easeOutQuad);
    final double panelIn = _part(0.04, 0.26);

    return ColoredBox(
      color: _SplashColors.sand,
      child: Stack(
        children: <Widget>[
          //===========================================
          // CAMPUS PHOTO (slow zoom out)
          //===========================================
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: photoHeight,
            child: Opacity(
              opacity: photoIn,
              child: ClipRect(
                child: Transform.scale(
                  scale: zoom,
                  alignment: const Alignment(0, 0.3),
                  child: const Image(
                    image: _campus,
                    fit: BoxFit.cover,
                    alignment: Alignment(0.05, 0),
                  ),
                ),
              ),
            ),
          ),

          // Soft light behind the pyramid, so it stands out
          // from the busy photo.
          Positioned(
            left: 0,
            right: 0,
            top: photoHeight * 0.38,
            height: photoHeight * 0.56,
            child: Opacity(
              opacity: _part(0.08, 0.36),
              // Fades out fully before the box edges (no seam).
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 0.5,
                    colors: <Color>[
                      Color(0xA6F7F1E6),
                      Color(0x55F7F1E6),
                      Color(0x00F7F1E6),
                    ],
                    stops: <double>[0, 0.55, 1],
                  ),
                ),
              ),
            ),
          ),

          //===========================================
          // SAND PANEL with a gentle curved top
          //===========================================
          Positioned(
            left: 0,
            right: 0,
            top: panelTop + (1 - panelIn) * 40,
            bottom: 0,
            child: Opacity(
              opacity: panelIn,
              child: ClipPath(
                clipper: const _CurvedTopClipper(),
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        _SplashColors.sand,
                        _SplashColors.sandDeep,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          //===========================================
          // PYRAMID + ORBITING ICONS
          //===========================================
          Positioned(
            left: 0,
            right: 0,
            top: photoHeight * 0.42,
            height: photoHeight * 0.46,
            child: _emblem(size.width),
          ),

          //===========================================
          // NAME, TAGLINE, POWERED BY, MOVING BAR
          //===========================================
          // Centred in the sand panel, a little above the middle.
          Positioned(
            left: 24,
            right: 24,
            top: panelTop + 30,
            bottom: 0,
            child: Align(
              alignment: const Alignment(0, -0.2),
              // Shrinks a little on very small phones.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _words(size.width),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emblem(double width) {
    final double appear = _part(0.07, 0.34, Curves.easeOutBack);
    final double show = _part(0.07, 0.3);
    final double planets = _part(0.16, 0.4);

    // Gentle float: up and down, a tiny tilt and breath.
    final double wave = _calm ? 0 : math.sin(_orbit.value * math.pi * 2 * 3);
    final double pyramidWidth = math.min(width * 0.5, 230);
    final double pyramidHeight = pyramidWidth * 402 / 936;

    // Orbit: a tilted ellipse around the pyramid.
    final double rx = pyramidWidth * 0.86;
    final double ry = rx * 0.3;
    final double spin = _calm ? 0.2 : _orbit.value;

    const List<IconData> icons = <IconData>[
      Icons.chat_bubble_rounded,
      Icons.favorite_rounded,
      Icons.groups_rounded,
    ];

    // Each planet: position on the ellipse, and whether it
    // is behind the pyramid (top half) or in front.
    final List<({IconData icon, Offset at, double depth})> placed = [
      for (int i = 0; i < icons.length; i++)
        () {
          final double angle = (spin + i / icons.length) * math.pi * 2;
          return (
            icon: icons[i],
            at: Offset(math.cos(angle) * rx, math.sin(angle) * ry),
            depth: math.sin(angle),
          );
        }(),
    ]..sort((a, b) => a.depth.compareTo(b.depth));

    Widget planet(({IconData icon, Offset at, double depth}) p) {
      // Far side: smaller and softer; near side: bigger.
      final double scale = 0.78 + (p.depth + 1) * 0.16;
      final double size = 38 * scale;
      return Transform.translate(
        offset: p.at,
        child: Opacity(
          opacity: planets * (0.72 + (p.depth + 1) * 0.14),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: _SplashColors.navy, width: 2),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x330D2A57),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Icon(p.icon, size: size * 0.5, color: _SplashColors.navy),
          ),
        ),
      );
    }

    final Widget pyramid = Transform.translate(
      offset: Offset(0, (1 - appear) * 26 + wave * 4),
      child: Transform.rotate(
        angle: wave * 0.02,
        child: Transform.scale(
          scale: (0.82 + 0.18 * appear) * (1 + wave * 0.012),
          child: Opacity(
            opacity: show,
            child: Image(
              image: _pyramid,
              width: pyramidWidth,
              height: pyramidHeight,
              color: _SplashColors.navy,
              colorBlendMode: BlendMode.srcIn,
            ),
          ),
        ),
      ),
    );

    return Center(
      child: Transform.rotate(
        angle: -0.1,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: <Widget>[
            // The orbit path.
            Opacity(
              opacity: planets * 0.9,
              child: CustomPaint(
                size: Size(rx * 2, ry * 2),
                painter: const _OrbitPainter(),
              ),
            ),
            for (final p in placed)
              if (p.depth < 0) planet(p),
            Transform.rotate(angle: 0.1, child: pyramid),
            for (final p in placed)
              if (p.depth >= 0) planet(p),
          ],
        ),
      ),
    );
  }

  Widget _words(double width) {
    Widget rise(double start, Widget child) {
      final double t = _part(start, start + 0.18);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 14),
          child: child,
        ),
      );
    }

    final double tagline = _part(0.3, 0.5);
    final double bar = _part(0.38, 0.97, Curves.easeInOutCubic);
    final double barWidth = math.min(width * 0.56, 260);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        rise(
          0.22,
          const Text(
            'Nubify',
            style: TextStyle(
              fontFamily: 'serif',
              fontSize: 48,
              height: 1.05,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: _SplashColors.navy,
              decoration: TextDecoration.none,
            ),
          ),
        ),
        const SizedBox(height: 10),
        rise(
          0.3,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: _SplashColors.bronze,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'CAMPUS SOCIAL',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  // Letters settle together as it appears.
                  letterSpacing: 3.2 + (1 - tagline) * 3,
                  color: _SplashColors.bronze,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        rise(
          0.36,
          const Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(text: 'Powered by '),
                TextSpan(
                  text: 'Digitaldoc',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _SplashColors.navySoft,
                  ),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: _SplashColors.ink,
              decoration: TextDecoration.none,
            ),
          ),
        ),
        const SizedBox(height: 26),
        Opacity(
          opacity: _part(0.34, 0.44),
          child: SizedBox(
            width: barWidth + 12,
            height: 14,
            child: CustomPaint(painter: _BarPainter(progress: bar)),
          ),
        ),
      ],
    );
  }
}

//===================================================
// PAINTERS
//===================================================

class _CurvedTopClipper extends CustomClipper<Path> {
  const _CurvedTopClipper();

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 34)
      ..quadraticBezierTo(size.width / 2, -12, size.width, 34)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = const Color(0x990D2A57);
    final Rect oval = Offset.zero & size;

    // Dashed ellipse.
    const int dashes = 46;
    for (int i = 0; i < dashes; i += 2) {
      canvas.drawArc(
        oval,
        i / dashes * math.pi * 2,
        1 / dashes * math.pi * 2,
        false,
        line,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter oldDelegate) => false;
}

/// A thin track that fills from left to right, ending in a
/// small arrow, like a road being travelled.
class _BarPainter extends CustomPainter {
  const _BarPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final double y = size.height / 2;
    final double end = size.width - 12;

    final Paint track = Paint()
      ..color = _SplashColors.track
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, y), Offset(end, y), track);

    final double x = end * progress;
    final Paint fill = Paint()
      ..shader = const LinearGradient(
        colors: <Color>[_SplashColors.navySoft, _SplashColors.navy],
      ).createShader(Rect.fromLTWH(0, 0, end, size.height))
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    if (x > 0) {
      canvas.drawLine(Offset(0, y), Offset(x, y), fill);
    }

    // Arrow head riding at the front of the fill.
    final Paint head = Paint()
      ..color = _SplashColors.navy
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double tip = x + 8;
    canvas.drawPath(
      Path()
        ..moveTo(tip - 6, y - 5)
        ..lineTo(tip, y)
        ..lineTo(tip - 6, y + 5),
      head,
    );
  }

  @override
  bool shouldRepaint(covariant _BarPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

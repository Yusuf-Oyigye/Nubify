import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

//===================================================
// NUBIFY SPLASH SCREEN
//
// Shown each time the app opens, on top of the app while
// it starts underneath (so it adds no waiting):
// - four NUB campus photos, two seconds each, changing
//   with a soft diagonal sweep and a slow cinematic zoom,
// - the sand panel changing colour to match each photo,
// - the Nubify pyramid floating gently, with icons
//   orbiting it like planets: chat, heart, group and cart
//   side to side; AI, globe, microphone and graduation
//   cap up and down,
// - "Nubify", "Campus Social", "Powered by Digitaldoc"
//   and a moving bar that fills across the whole show,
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
  // makes the animation stutter. It still has several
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
// COLOURS (deep navy like the logo, bronze for the
// small details; the panel colours come from the photos)
//===================================================

class _SplashColors {
  static const Color navy = Color(0xFF0D2A57);
  static const Color navySoft = Color(0xFF1F4A8A);
  static const Color bronze = Color(0xFF8C6A3E);
  static const Color ink = Color(0xFF5F574C);
}

//===================================================
// THE FOUR CAMPUS PHOTOS (in this order), each with the
// panel colour that matches it
//===================================================

class _SplashPhoto {
  const _SplashPhoto({
    required this.image,
    required this.alignment,
    required this.panel,
    required this.panelDeep,
    required this.sweepFrom,
    required this.sweepTo,
    required this.drift,
  });

  final AssetImage image;

  /// Which part of the wide photo shows on a tall phone.
  final Alignment alignment;

  /// Panel colour (top) and its deeper shade (bottom).
  final Color panel;
  final Color panelDeep;

  /// Direction of the soft sweep that brings it in.
  final Alignment sweepFrom;
  final Alignment sweepTo;

  /// Slow sideways drift: 1 = to the left, -1 = right.
  final double drift;
}

const List<_SplashPhoto> _photos = <_SplashPhoto>[
  // 1. The NUB building with the orange sign: warm sand
  //    (the same sand as the phone's start screen).
  _SplashPhoto(
    image: AssetImage('assets/images/splash/campus_1.jpg'),
    alignment: Alignment(-0.19, 0),
    panel: Color(0xFFF4ECDF),
    panelDeep: Color(0xFFEADCC6),
    sweepFrom: Alignment.topLeft,
    sweepTo: Alignment.bottomRight,
    drift: 1,
  ),
  // 2. The pyramid building and its gardens: soft sage.
  _SplashPhoto(
    image: AssetImage('assets/images/splash/campus_2.jpg'),
    alignment: Alignment(0.26, 0),
    panel: Color(0xFFEAEEDC),
    panelDeep: Color(0xFFDCE3C9),
    sweepFrom: Alignment.topLeft,
    sweepTo: Alignment.bottomRight,
    drift: -1,
  ),
  // 3. Nahda University plaza: stone mist.
  _SplashPhoto(
    image: AssetImage('assets/images/splash/campus_3.jpg'),
    alignment: Alignment(-0.07, 0),
    panel: Color(0xFFE7ECE8),
    panelDeep: Color(0xFFD5DFD9),
    sweepFrom: Alignment.bottomCenter,
    sweepTo: Alignment.topCenter,
    drift: 1,
  ),
  // 4. The pools from above: pale aqua.
  _SplashPhoto(
    image: AssetImage('assets/images/splash/campus_4.jpg'),
    alignment: Alignment.center,
    panel: Color(0xFFDEEFF3),
    panelDeep: Color(0xFFC9E3EA),
    sweepFrom: Alignment.topRight,
    sweepTo: Alignment.bottomLeft,
    drift: -1,
  ),
];

/// Side to side around the pyramid.
const List<IconData> _sideIcons = <IconData>[
  Icons.chat_bubble_rounded,
  Icons.favorite_rounded,
  Icons.groups_rounded,
  Icons.shopping_cart_rounded,
];

/// Up and down around the pyramid.
const List<IconData> _upDownIcons = <IconData>[
  Icons.auto_awesome_rounded, // AI
  Icons.public_rounded, // globe
  Icons.mic_rounded,
  Icons.school_rounded, // graduation cap
];

class NubifySplash extends StatefulWidget {
  const NubifySplash({
    super.key,
    required this.onFinished,
    this.onAppCanStart,
  });

  final VoidCallback onFinished;

  /// Called once the opening animation has played.
  final VoidCallback? onAppCanStart;

  /// Each photo shows for two seconds.
  static const double photoSeconds = 2;

  /// How long the splash shows before fading out
  /// (four photos, two seconds each).
  static const Duration showFor = Duration(seconds: 8);
  static const Duration fadeOut = Duration(milliseconds: 550);

  @override
  State<NubifySplash> createState() => _NubifySplashState();
}

class _NubifySplashState extends State<NubifySplash>
    with TickerProviderStateMixin {
  static const AssetImage _pyramid = AssetImage(
    'assets/images/splash_pyramid.png',
  );

  /// When the app may start loading underneath (seconds).
  static const double _appStartAt = 0.95;

  /// How long each sweep from one photo to the next takes.
  static const double _sweepSeconds = 0.8;

  late final AnimationController _timeline = AnimationController(
    vsync: this,
    duration: NubifySplash.showFor,
  );

  // Endless: the side-to-side orbit and the gentle float.
  late final AnimationController _orbit = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );

  // Endless: the up-and-down orbit, a little slower.
  late final AnimationController _orbitUpDown = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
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

    // Start once the first photo is ready (or after a
    // moment, whatever comes first), so it never pops in.
    bool begun = false;
    void begin() {
      if (begun || !mounted) {
        return;
      }
      begun = true;
      _run();
    }

    precacheImage(_photos.first.image, context).whenComplete(begin);
    precacheImage(_pyramid, context);
    for (final _SplashPhoto photo in _photos.skip(1)) {
      precacheImage(photo.image, context);
    }
    Timer(const Duration(milliseconds: 600), begin);
  }

  Future<void> _run() async {
    if (_calm) {
      // Reduced motion: the first photo, everything in
      // place, no zoom or orbit, a short show.
      widget.onAppCanStart?.call();
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    } else {
      bool told = false;
      void tellWhenOpened() {
        if (!told && _seconds >= _appStartAt) {
          told = true;
          _timeline.removeListener(tellWhenOpened);
          widget.onAppCanStart?.call();
        }
      }

      _timeline.addListener(tellWhenOpened);
      unawaited(_orbit.repeat());
      unawaited(_orbitUpDown.repeat());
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
    _orbitUpDown.dispose();
    _exit.dispose();
    super.dispose();
  }

  /// Seconds into the show.
  double get _seconds =>
      _timeline.value * NubifySplash.showFor.inMilliseconds / 1000;

  // From [start] to [end] seconds (0..1), eased. With
  // reduced motion everything is simply in place.
  double _part(double start, double end, [Curve curve = Curves.easeOutCubic]) {
    if (_calm) {
      return 1;
    }
    final double t = ((_seconds - start) / (end - start)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  /// How far photo [index] has swept in over the one
  /// before it (index 1..3). Centred on its two-second mark.
  double _sweep(int index) {
    if (_calm) {
      return 0;
    }
    final double at = index * NubifySplash.photoSeconds;
    return _part(
      at - _sweepSeconds / 2,
      at + _sweepSeconds / 2,
      Curves.easeInOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        _timeline,
        _orbit,
        _orbitUpDown,
        _exit,
      ]),
      builder: (BuildContext context, _) {
        final double exit = Curves.easeInCubic.transform(_exit.value);

        // The panel colour follows the photo on screen.
        Color panel = _photos.first.panel;
        Color panelDeep = _photos.first.panelDeep;
        for (int i = 1; i < _photos.length; i++) {
          final double t = _sweep(i);
          panel = Color.lerp(panel, _photos[i].panel, t)!;
          panelDeep = Color.lerp(panelDeep, _photos[i].panelDeep, t)!;
        }

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: panelDeep,
          ),
          child: Opacity(
            opacity: 1 - exit,
            child: Transform.scale(
              scale: 1 + exit * 0.06,
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) =>
                    _scene(box.biggest, panel, panelDeep),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _scene(Size size, Color panel, Color panelDeep) {
    final double photoHeight = size.height * 0.66;
    final double panelTop = photoHeight - 34;
    final double panelIn = _part(0.14, 0.88);
    final Color glow = Color.lerp(panel, Colors.white, 0.45)!;

    return ColoredBox(
      key: const ValueKey<String>('splash-background'),
      color: panel,
      child: Stack(
        children: <Widget>[
          //===========================================
          // CAMPUS PHOTOS (sweep + slow zoom)
          //===========================================
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: photoHeight,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: _photoLayers(),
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
              opacity: _part(0.27, 1.22),
              // Fades out fully before the box edges (no seam).
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 0.5,
                    colors: <Color>[
                      glow.withValues(alpha: 0.65),
                      glow.withValues(alpha: 0.33),
                      glow.withValues(alpha: 0),
                    ],
                    stops: const <double>[0, 0.55, 1],
                  ),
                ),
              ),
            ),
          ),

          //===========================================
          // PANEL with a gentle curved top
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
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[panel, panelDeep],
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
          // Centred in the panel, a little above the middle.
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
                child: _words(
                  size.width,
                  Color.lerp(panelDeep, _SplashColors.navy, 0.1)!,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // PHOTOS
  //===================================================

  /// The photos on screen right now: the current one and,
  /// during a sweep, the next one coming in over it.
  List<Widget> _photoLayers() {
    final List<Widget> layers = <Widget>[];
    for (int i = 0; i < _photos.length; i++) {
      final double shown = i == 0 ? 1 : _sweep(i);
      if (shown <= 0) {
        break;
      }
      // Fully covered by the next photo: skip it.
      final bool covered = i + 1 < _photos.length && _sweep(i + 1) >= 1;
      if (!covered) {
        layers.add(_photo(i));
      }
    }
    return layers;
  }

  Widget _photo(int index) {
    final _SplashPhoto photo = _photos[index];
    final double at = index * NubifySplash.photoSeconds;

    // Slow cinematic zoom out and drift, across the
    // photo's whole time on screen.
    final double start = index == 0 ? 0 : at - _sweepSeconds / 2;
    final double life = _calm
        ? 0.5
        : _part(start, at + NubifySplash.photoSeconds + 0.4, Curves.easeOutQuad);
    // Never below 1.04, so the drift never shows an edge.
    final double zoom = 1.14 - 0.1 * life;
    final double drift = photo.drift * (life - 0.5) * -16;

    final Widget image = Transform.translate(
      offset: Offset(drift, 0),
      child: Transform.scale(
        scale: zoom,
        alignment: Alignment(photo.alignment.x, 0.3),
        child: Image(
          image: photo.image,
          fit: BoxFit.cover,
          alignment: photo.alignment,
          gaplessPlayback: true,
        ),
      ),
    );

    if (index == 0) {
      // The first photo fades in from the sand.
      return Opacity(opacity: _part(0, 0.9), child: image);
    }
    return _softSweep(
      image,
      _sweep(index),
      photo.sweepFrom,
      photo.sweepTo,
    );
  }

  /// Reveals [child] with a soft-edged line moving from
  /// [from] to [to].
  Widget _softSweep(Widget child, double t, Alignment from, Alignment to) {
    if (t >= 1) {
      return child;
    }
    const double soft = 0.35;
    final double edge = -soft + t * (1 + soft);
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (Rect bounds) => LinearGradient(
        begin: from,
        end: to,
        colors: const <Color>[
          Color(0xFFFFFFFF),
          Color(0xFFFFFFFF),
          Color(0x00FFFFFF),
          Color(0x00FFFFFF),
        ],
        stops: <double>[
          0,
          edge.clamp(0.0, 1.0),
          (edge + soft).clamp(0.0, 1.0),
          1,
        ],
      ).createShader(bounds),
      child: child,
    );
  }

  //===================================================
  // PYRAMID + ORBITS
  //===================================================

  Widget _emblem(double width) {
    final double appear = _part(0.24, 1.16, Curves.easeOutBack);
    final double show = _part(0.24, 1.02);
    final double sideIn = _part(0.54, 1.36);
    final double upDownIn = _part(0.8, 1.6);

    // Gentle float: up and down, a tiny tilt and breath.
    final double wave = _calm ? 0 : math.sin(_orbit.value * math.pi * 2 * 3);
    final double pyramidWidth = math.min(width * 0.5, 230);
    final double pyramidHeight = pyramidWidth * 402 / 936;

    // A wide, flat ring tilted a little (side to side), and
    // a tall, narrow one leaning the other way (up and down).
    final _Ring side = _Ring(
      rx: pyramidWidth * 0.86,
      ry: pyramidWidth * 0.86 * 0.3,
      tilt: -0.1,
    );
    final _Ring upDown = _Ring(
      rx: pyramidWidth * 0.3,
      ry: pyramidWidth * 0.62,
      tilt: 0.24,
    );

    final double sideTurn = _calm ? 0.2 : _orbit.value;
    // Opposite direction to the side ring.
    final double upDownTurn = _calm ? 0.1 : -_orbitUpDown.value;

    final List<_Planet> planets = <_Planet>[
      // Side ring: front is the bottom half.
      for (int i = 0; i < _sideIcons.length; i++)
        () {
          final double turn = sideTurn + i / _sideIcons.length;
          return _Planet(
            icon: _sideIcons[i],
            at: side.at(turn),
            depth: math.sin(turn * math.pi * 2),
            dark: false,
            appear: sideIn,
          );
        }(),
      // Up-and-down ring: front is the right half, so the
      // icons go up behind the pyramid and come down in front.
      for (int i = 0; i < _upDownIcons.length; i++)
        () {
          final double turn = upDownTurn + (i + 0.5) / _upDownIcons.length;
          return _Planet(
            icon: _upDownIcons[i],
            at: upDown.at(turn),
            depth: math.cos(turn * math.pi * 2),
            dark: true,
            appear: upDownIn,
          );
        }(),
    ]..sort((_Planet a, _Planet b) => a.depth.compareTo(b.depth));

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
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          // The two orbit paths.
          _ringPath(side, sideIn * 0.9),
          _ringPath(upDown, upDownIn * 0.7),
          for (final _Planet p in planets)
            if (p.depth < 0) _planet(p),
          pyramid,
          for (final _Planet p in planets)
            if (p.depth >= 0) _planet(p),
        ],
      ),
    );
  }

  Widget _ringPath(_Ring ring, double opacity) {
    return Opacity(
      opacity: opacity,
      child: Transform.rotate(
        angle: ring.tilt,
        child: CustomPaint(
          size: Size(ring.rx * 2, ring.ry * 2),
          painter: const _OrbitPainter(),
        ),
      ),
    );
  }

  Widget _planet(_Planet p) {
    // Far side: smaller and softer; near side: bigger.
    final double scale = 0.78 + (p.depth + 1) * 0.16;
    final double size = 36 * scale;
    return Transform.translate(
      offset: p.at,
      child: Opacity(
        opacity: p.appear * (0.72 + (p.depth + 1) * 0.14),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            // Side ring: white planets; up-and-down ring:
            // navy planets, so the two rings read apart.
            color: p.dark ? _SplashColors.navy : Colors.white,
            shape: BoxShape.circle,
            border: Border.all(
              color: p.dark ? Colors.white : _SplashColors.navy,
              width: p.dark ? 1.6 : 2,
            ),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x330D2A57),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Icon(
            p.icon,
            size: size * 0.5,
            color: p.dark ? Colors.white : _SplashColors.navy,
          ),
        ),
      ),
    );
  }

  //===================================================
  // WORDS + MOVING BAR
  //===================================================

  Widget _words(double width, Color track) {
    Widget rise(double start, Widget child) {
      final double t = _part(start, start + 0.61);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 14),
          child: child,
        ),
      );
    }

    final double tagline = _part(1.02, 1.7);
    // Fills across the whole show, one photo at a time.
    final double bar = _part(1.3, 7.9, Curves.easeInOut);
    final double barWidth = math.min(width * 0.56, 260);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        rise(
          0.75,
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
          1.02,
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
          1.22,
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
          opacity: _part(1.16, 1.5),
          child: SizedBox(
            width: barWidth + 12,
            height: 14,
            child: CustomPaint(
              painter: _BarPainter(progress: bar, track: track),
            ),
          ),
        ),
      ],
    );
  }
}

//===================================================
// ORBIT HELPERS
//===================================================

/// An oval orbit around the pyramid, tilted by [tilt].
class _Ring {
  const _Ring({required this.rx, required this.ry, required this.tilt});

  final double rx;
  final double ry;
  final double tilt;

  /// The point [turn] of the way round (0..1), tilted.
  Offset at(double turn) {
    final double a = turn * math.pi * 2;
    final double x = math.cos(a) * rx;
    final double y = math.sin(a) * ry;
    return Offset(
      x * math.cos(tilt) - y * math.sin(tilt),
      x * math.sin(tilt) + y * math.cos(tilt),
    );
  }
}

/// One orbiting icon: where it is and how near (-1 far
/// behind the pyramid, 1 right in front).
class _Planet {
  const _Planet({
    required this.icon,
    required this.at,
    required this.depth,
    required this.dark,
    required this.appear,
  });

  final IconData icon;
  final Offset at;
  final double depth;
  final bool dark;
  final double appear;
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
  const _BarPainter({required this.progress, required this.track});

  final double progress;

  /// Track colour, a shade of the panel.
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final double y = size.height / 2;
    final double end = size.width - 12;

    final Paint trackPaint = Paint()
      ..color = track
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, y), Offset(end, y), trackPaint);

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
      oldDelegate.progress != progress || oldDelegate.track != track;
}

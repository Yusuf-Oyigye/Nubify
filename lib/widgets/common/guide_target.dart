import 'dart:math' as math;

import 'package:flutter/material.dart';

//===================================================
// GUIDE TARGETS AND SPOTLIGHT
//
// A guide can point at the exact thing it talks about.
// Screens wrap that thing in GuideTarget(id: ...); the
// guide asks GuideTargets.rectOf(id) where it is on the
// screen and GuideSpotlight dims everything else, lights
// it up with a ring and points a bouncing arrow at it.
//
// No GlobalKeys: the same id can appear on two screens at
// once without any clash (the newest one is used), so a
// guide can never break a page.
//===================================================

class GuideTarget extends StatefulWidget {
  const GuideTarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<GuideTarget> createState() => _GuideTargetState();
}

class _GuideTargetState extends State<GuideTarget> {
  @override
  void initState() {
    super.initState();
    GuideTargets._targets[widget.id] = this;
  }

  @override
  void didUpdateWidget(GuideTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      GuideTargets._forget(oldWidget.id, this);
      GuideTargets._targets[widget.id] = this;
    }
  }

  @override
  void dispose() {
    GuideTargets._forget(widget.id, this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

abstract final class GuideTargets {
  static final Map<String, _GuideTargetState> _targets = <String, _GuideTargetState>{};

  static void _forget(String id, _GuideTargetState state) {
    if (identical(_targets[id], state)) _targets.remove(id);
  }

  /// True while something tagged [id] is on a screen.
  static bool isShowing(String id) => _targets[id]?.mounted ?? false;

  /// Where [id] is on the screen (global coordinates), or
  /// null when it is not showing right now.
  static Rect? rectOf(String? id) {
    if (id == null) return null;
    final _GuideTargetState? state = _targets[id];
    if (state == null || !state.mounted) return null;
    final RenderObject? box = state.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) {
      return null;
    }
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

/// The dimmed screen with a lit hole around [target], a
/// pulsing ring and a bouncing arrow pointing at it, with
/// [card] placed above or below the target (centred when
/// there is no target). [target] is in this widget's own
/// coordinates; use [GuideSpotlight.measure] to get it.
class GuideSpotlight extends StatefulWidget {
  const GuideSpotlight({
    super.key,
    required this.targetId,
    required this.card,
    this.onTapOutside,
    this.scrim = const Color(0x8C000000),
    this.ring = const Color(0xFF29B6F6),
    this.cardWidth = 420,
  });

  /// What the arrow points at (null: no arrow).
  final String? targetId;
  final Widget card;
  final VoidCallback? onTapOutside;
  final Color scrim;
  final Color ring;
  final double cardWidth;

  @override
  State<GuideSpotlight> createState() => _GuideSpotlightState();
}

class _GuideSpotlightState extends State<GuideSpotlight> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  Rect? _target;

  @override
  void initState() {
    super.initState();
    _measureSoon();
  }

  @override
  void didUpdateWidget(GuideSpotlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetId != widget.targetId) _measureSoon();
  }

  // After layout: where is the target relative to us?
  void _measureSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final Rect? global = GuideTargets.rectOf(widget.targetId);
      final RenderObject? me = context.findRenderObject();
      Rect? local;
      if (global != null && me is RenderBox && me.hasSize) {
        final Offset topLeft = me.globalToLocal(global.topLeft);
        local = topLeft & global.size;
        // Off our area (scrolled away): no arrow.
        if (!(Offset.zero & me.size).overlaps(local)) local = null;
      }
      if (local != _target) setState(() => _target = local);
    });
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size size = constraints.biggest;
        final Rect? target = _target?.inflate(6);
        final double cardWidth = math.min(widget.cardWidth, size.width - 28);
        final double left = (size.width - cardWidth) / 2;

        // Card on the other half from the target.
        final bool targetLow = target != null && target.center.dy > size.height / 2;
        const double arrowSize = 46;

        final List<Widget> layers = <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTapOutside,
              child: CustomPaint(painter: _ScrimPainter(hole: target, color: widget.scrim)),
            ),
          ),
        ];

        if (target != null) {
          // Pulsing ring around the target.
          layers.add(
            Positioned.fromRect(
              rect: target,
              child: IgnorePointer(
                child: FadeTransition(
                  opacity: Tween<double>(begin: 0.55, end: 1).animate(_pulse),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: widget.ring, width: 3),
                      boxShadow: <BoxShadow>[
                        BoxShadow(color: widget.ring.withValues(alpha: 0.5), blurRadius: 14),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );

          // The arrow, just outside the target, pointing at it.
          final double arrowLeft = (target.center.dx - arrowSize / 2).clamp(4.0, size.width - arrowSize - 4);
          final double arrowTop = targetLow
              ? math.max(4.0, target.top - arrowSize - 4)
              : math.min(size.height - arrowSize - 4, target.bottom + 4);
          layers.add(
            Positioned(
              left: arrowLeft,
              top: arrowTop,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (BuildContext context, Widget? child) => Transform.translate(
                    offset: Offset(0, (targetLow ? -1 : 1) * -8 * Curves.easeInOut.transform(_pulse.value)),
                    child: child,
                  ),
                  child: Icon(
                    targetLow ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                    size: arrowSize,
                    color: Colors.white,
                    shadows: <Shadow>[Shadow(color: widget.ring, blurRadius: 12)],
                  ),
                ),
              ),
            ),
          );

          // The card beyond the arrow.
          layers.add(
            targetLow
                ? Positioned(
                    left: left,
                    width: cardWidth,
                    bottom: math.min(size.height - 80, size.height - target.top + arrowSize + 10),
                    child: widget.card,
                  )
                : Positioned(
                    left: left,
                    width: cardWidth,
                    top: math.min(size.height - 160, target.bottom + arrowSize + 10),
                    child: widget.card,
                  ),
          );
        } else {
          layers.add(
            Positioned(
              left: left,
              width: cardWidth,
              bottom: size.height * 0.2,
              child: widget.card,
            ),
          );
        }

        return Stack(children: layers);
      },
    );
  }
}

class _ScrimPainter extends CustomPainter {
  _ScrimPainter({required this.hole, required this.color});

  final Rect? hole;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Path all = Path()..addRect(Offset.zero & size);
    final Rect? h = hole;
    final Path shape = h == null
        ? all
        : Path.combine(
            PathOperation.difference,
            all,
            Path()..addRRect(RRect.fromRectAndRadius(h, const Radius.circular(14))),
          );
    canvas.drawPath(shape, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ScrimPainter oldDelegate) => oldDelegate.hole != hole || oldDelegate.color != color;
}

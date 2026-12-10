import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/admin/admin_catalog.dart';
import '../profile/person_picture.dart';

//===================================================
// NUBIFY VERIFICATION SEAL
//
// An original Nubify seal: a rosette with twelve soft
// lobes, a thin darker outline and a bold check.
//   Gold   the Super Admin only (always on)
//   Green  officially appointed Nubify personnel
//   Blue   eligible students and users
// Only the highest one shows. Badges are set by the
// backend rules (users/{uid}.verifiedBadge); gold is fixed
// to the Super Admin account and can never be assigned.
//===================================================

enum NubifyBadgeLevel { gold, green, blue }

abstract final class NubifyBadges {
  /// The badge to show for [uid], given their profile's
  /// `verifiedBadge` value.
  static NubifyBadgeLevel? levelFor(String uid, String stored) {
    if (uid.trim().isNotEmpty && uid == nubifySuperAdminUid) return NubifyBadgeLevel.gold;
    return switch (stored.trim()) {
      'green' => NubifyBadgeLevel.green,
      'blue' => NubifyBadgeLevel.blue,
      _ => null,
    };
  }

  static String label(NubifyBadgeLevel level) => switch (level) {
    NubifyBadgeLevel.gold => 'Gold verified: Nubify Super Admin',
    NubifyBadgeLevel.green => 'Green verified: official Nubify personnel',
    NubifyBadgeLevel.blue => 'Blue verified: verified Nubify member',
  };
}

class NubifyVerificationBadge extends StatelessWidget {
  const NubifyVerificationBadge({
    super.key,
    required this.level,
    this.size = 18,
    this.semanticLabel,
  });

  final NubifyBadgeLevel level;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel ?? NubifyBadges.label(level),
      image: true,
      child: Tooltip(
        message: NubifyBadges.label(level),
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(painter: _SealPainter(level)),
        ),
      ),
    );
  }
}

class _SealPainter extends CustomPainter {
  const _SealPainter(this.level);

  final NubifyBadgeLevel level;

  List<Color> get _fill => switch (level) {
    NubifyBadgeLevel.gold => const <Color>[Color(0xFFFFE082), Color(0xFFF2B01E), Color(0xFFC98A06)],
    NubifyBadgeLevel.green => const <Color>[Color(0xFF7BE0A6), Color(0xFF22B567), Color(0xFF14854A)],
    NubifyBadgeLevel.blue => const <Color>[Color(0xFF8FD8FF), Color(0xFF29B6F6), Color(0xFF1576C9)],
  };

  Color get _edge => switch (level) {
    NubifyBadgeLevel.gold => const Color(0xFF9A6A00),
    NubifyBadgeLevel.green => const Color(0xFF0E6B3A),
    NubifyBadgeLevel.blue => const Color(0xFF0F5AA0),
  };

  Color get _check => level == NubifyBadgeLevel.gold ? const Color(0xFF3D2A00) : Colors.white;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide;
    final Offset c = Offset(s / 2, s / 2);
    const int lobes = 12;
    const double step = 2 * math.pi / lobes;
    final double inner = s * 0.42;
    final double control = s * 0.56;
    Offset at(double angle, double radius) =>
        c + Offset(math.cos(angle), math.sin(angle)) * radius;

    // The rosette: twelve rounded lobes, one curve each,
    // from valley to valley around the lobe's tip.
    final Offset start = at(-math.pi / 2 - step / 2, inner);
    final Path seal = Path()..moveTo(start.dx, start.dy);
    for (int i = 0; i < lobes; i++) {
      final double lobe = -math.pi / 2 + i * step;
      final Offset tip = at(lobe, control);
      final Offset end = at(lobe + step / 2, inner);
      seal.quadraticBezierTo(tip.dx, tip.dy, end.dx, end.dy);
    }
    seal.close();

    final Rect box = Offset.zero & Size(s, s);
    canvas.drawPath(
      seal,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _fill,
        ).createShader(box),
    );
    canvas.drawPath(
      seal,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, s * 0.05)
        ..color = _edge,
    );

    // A soft inner ring.
    canvas.drawCircle(
      c,
      s * 0.3,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.5, s * 0.025)
        ..color = Colors.white.withValues(alpha: 0.35),
    );

    // The check.
    final Path tick = Path()
      ..moveTo(s * 0.32, s * 0.52)
      ..lineTo(s * 0.45, s * 0.64)
      ..lineTo(s * 0.69, s * 0.38);
    canvas.drawPath(
      tick,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = math.max(1.4, s * 0.11)
        ..color = _check,
    );
  }

  @override
  bool shouldRepaint(_SealPainter oldDelegate) => oldDelegate.level != level;
}

//===================================================
// THE BADGE FOR A PERSON (beside their name)
//
// Gold shows at once for the Super Admin; others are read
// once per session from their profile (shared with their
// picture), so lists of posts stay fast.
//===================================================

class UserVerifiedBadge extends StatefulWidget {
  const UserVerifiedBadge({
    super.key,
    required this.uid,
    this.size = 16,
    this.storedBadge,
    this.padding = const EdgeInsets.only(left: 4),
  });

  final String uid;
  final double size;

  /// Already known (e.g. the profile screen read it).
  final String? storedBadge;
  final EdgeInsets padding;

  @override
  State<UserVerifiedBadge> createState() => _UserVerifiedBadgeState();
}

class _UserVerifiedBadgeState extends State<UserVerifiedBadge> {
  String _stored = '';

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(UserVerifiedBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.storedBadge != widget.storedBadge) {
      _read();
    }
  }

  void _read() {
    if (widget.storedBadge != null) {
      _stored = widget.storedBadge!;
      return;
    }
    if (widget.uid.trim().isEmpty || widget.uid == nubifySuperAdminUid) return;
    final PersonPictureInfo? known = PersonPictures.cached(widget.uid);
    if (known != null) {
      _stored = known.badge;
      return;
    }
    PersonPictures.load(widget.uid).then((PersonPictureInfo? info) {
      if (mounted && info != null && info.badge != _stored) {
        setState(() => _stored = info.badge);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final NubifyBadgeLevel? level = NubifyBadges.levelFor(widget.uid, _stored);
    if (level == null) return const SizedBox.shrink();
    return Padding(
      padding: widget.padding,
      child: NubifyVerificationBadge(level: level, size: widget.size),
    );
  }
}

//===================================================
// A NAME WITH ITS BADGE RIGHT AFTER IT
//
// For lists, cards and seats: the name shortens with
// "…" when there is no room, the badge always shows.
// [bounded] false where the width is open-ended (e.g. a
// column inside a row without Expanded).
//===================================================

class NameWithBadge extends StatelessWidget {
  const NameWithBadge({
    super.key,
    required this.uid,
    required this.text,
    this.style,
    this.badgeSize = 15,
    this.storedBadge,
    this.maxLines = 1,
    this.textAlign,
    this.center = false,
    this.bounded = true,
  });

  final String uid;
  final String text;
  final TextStyle? style;
  final double badgeSize;
  final String? storedBadge;
  final int maxLines;
  final TextAlign? textAlign;
  final bool center;
  final bool bounded;

  @override
  Widget build(BuildContext context) {
    final Widget label = Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
      style: style,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: center ? MainAxisAlignment.center : MainAxisAlignment.start,
      children: <Widget>[
        if (bounded) Flexible(child: label) else label,
        UserVerifiedBadge(uid: uid, size: badgeSize, storedBadge: storedBadge),
      ],
    );
  }
}

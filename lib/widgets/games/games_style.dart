import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

//===================================================
// NUBIFY GAMES: LOOK
//
// Deep navy, emerald felt, walnut and brass, with soft
// gold for what matters (your turn, the winner, rank 1).
// Calm and grown-up: no neon, few colours, lots of space.
//===================================================

class GamesColors {
  GamesColors._();

  static const Color background = Color(0xFF0A1020);
  static const Color backgroundTop = Color(0xFF111B31);
  static const Color surface = Color(0xFF131D33);
  static const Color surfaceHigh = Color(0xFF1A2642);
  static const Color line = Color(0xFF26324D);

  static const Color ivory = Color(0xFFF3EEE3);
  static const Color muted = Color(0xFF8E99B3);
  static const Color faint = Color(0xFF5C6784);

  static const Color gold = Color(0xFFD9B46A);
  static const Color goldSoft = Color(0xFFEBD29A);
  static const Color goldDeep = Color(0xFF9C7A3C);

  static const Color felt = Color(0xFF0F6049);
  static const Color feltDeep = Color(0xFF093A2D);
  static const Color emerald = Color(0xFF2FA37E);

  static const Color walnut = Color(0xFF4A2D1B);
  static const Color walnutDeep = Color(0xFF2B190F);

  static const Color danger = Color(0xFFE07A6A);
  static const Color live = Color(0xFFE5484D);

  static const Color silver = Color(0xFFC9D1DC);
  static const Color bronze = Color(0xFFD39A6A);

  static const LinearGradient page = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[backgroundTop, background],
  );

  static const LinearGradient goldButton = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[goldSoft, gold, goldDeep],
    stops: <double>[0, 0.45, 1],
  );

  static Color rankColor(int rank) => switch (rank) {
    1 => gold,
    2 => silver,
    3 => bronze,
    _ => muted,
  };

  static Color tierColor(String tier) => switch (tier) {
    'Legend' => const Color(0xFFFFC94D),
    'Grandmaster' => const Color(0xFFFF7A7A),
    'Master' => const Color(0xFFC59BFF),
    'Diamond' => const Color(0xFF9AD7F0),
    'Platinum' => const Color(0xFFB8C7D9),
    'Gold' => gold,
    'Silver' => silver,
    _ => bronze,
  };
}

/// A rounded panel with a fine border.
class GamesPanel extends StatelessWidget {
  const GamesPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.highlight = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  /// A gold edge (your turn, an invite).
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: GamesColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: highlight
              ? GamesColors.gold.withValues(alpha: 0.7)
              : GamesColors.line,
          width: highlight ? 1.4 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// The main action: soft gold.
class GamesGoldButton extends StatelessWidget {
  const GamesGoldButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null && !busy;
    final Widget content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (busy)
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: GamesColors.background,
            ),
          )
        else if (icon != null)
          Icon(icon, size: 20, color: GamesColors.background),
        if (busy || icon != null) const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: GamesColors.background,
              fontWeight: FontWeight.w800,
              fontSize: 15,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ],
    );
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: GamesColors.goldButton,
          borderRadius: BorderRadius.circular(16),
          boxShadow: enabled
              ? <BoxShadow>[
                  BoxShadow(
                    color: GamesColors.gold.withValues(alpha: 0.25),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: enabled ? onPressed : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet outlined action.
class GamesQuietButton extends StatelessWidget {
  const GamesQuietButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = GamesColors.ivory,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 18),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.35)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      ),
    );
  }
}

/// A round photo with an optional gold ring (whose turn).
class GamesAvatar extends StatelessWidget {
  const GamesAvatar({
    super.key,
    required this.name,
    required this.photoUrl,
    this.size = 40,
    this.ring,
  });

  final String name;
  final String photoUrl;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final String initial = name.trim().isEmpty
        ? '?'
        : name.trim().characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(ring == null ? 0 : 2.2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: ring == null ? null : Border.all(color: ring!, width: 2),
      ),
      child: CircleAvatar(
        backgroundColor: GamesColors.surfaceHigh,
        backgroundImage: photoUrl.trim().isNotEmpty
            ? CachedNetworkImageProvider(photoUrl.trim())
            : null,
        child: photoUrl.trim().isEmpty
            ? Text(
                initial,
                style: TextStyle(
                  color: GamesColors.ivory,
                  fontWeight: FontWeight.w800,
                  fontSize: size * 0.38,
                ),
              )
            : null,
      ),
    );
  }
}

/// "TITLE ····· action".
class GamesSectionTitle extends StatelessWidget {
  const GamesSectionTitle({
    super.key,
    required this.title,
    this.trailing,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 26, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    color: GamesColors.ivory,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      color: GamesColors.muted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A small pill: LIVE, PRIVATE, 8-BALL …
class GamesTag extends StatelessWidget {
  const GamesTag({
    super.key,
    required this.label,
    this.color = GamesColors.muted,
    this.icon,
    this.filled = false,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: filled ? 1 : 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(
              icon,
              size: 12,
              color: filled ? GamesColors.background : color,
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: filled ? GamesColors.background : color,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../l10n/nubify_text.dart';
import '../../screens/admin/admin_records_page.dart' show openAdminRecords;
import '../../services/admin/admin_service.dart' show AdminFailure;
import '../../utils/common/cairo_time.dart';

//===================================================
// ADMIN DASHBOARD BUILDING BLOCKS
//===================================================

abstract final class AdminColors {
  static const Color sky = Color(0xFF29B6F6);
  static const Color royal = Color(0xFF1565C0);
  static const Color gold = Color(0xFFF2B01E);
  static const Color green = Color(0xFF22B567);
  static const Color red = Color(0xFFE5484D);
  static const Color amber = Color(0xFFF59E0B);
  static const Color violet = Color(0xFF8B5CF6);

  static Color card(BuildContext context) => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF15202E)
      : Colors.white;

  static Color line(BuildContext context) => Theme.of(context).brightness == Brightness.dark
      ? Colors.white12
      : Colors.black12;

  static Color muted(BuildContext context) => Theme.of(context).colorScheme.onSurfaceVariant;
}

String adminNumber(num? value) {
  if (value == null) return '–';
  final int n = value.round();
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1)}M';
  if (n >= 10000) return '${(n / 1000).toStringAsFixed(0)}K';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '$n';
}

/// Dates and times in the dashboard are Cairo time.
String adminDate(DateTime? time, {bool withTime = false}) {
  if (time == null) return '–';
  final DateTime t = CairoTime.wallClock(time);
  String two(int v) => v.toString().padLeft(2, '0');
  final String date = '${two(t.day)}/${two(t.month)}/${t.year}';
  return withTime ? '$date · ${two(t.hour)}:${two(t.minute)}' : date;
}

/// A titled group of cards.
class AdminGroup extends StatelessWidget {
  const AdminGroup({super.key, required this.title, required this.children, this.subtitle});

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.tr(title),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2),
          ),
          if (subtitle != null) ...<Widget>[
            const SizedBox(height: 3),
            Text(context.tr(subtitle!), style: TextStyle(color: AdminColors.muted(context), fontSize: 12.5)),
          ],
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              final int columns = box.maxWidth >= 1000
                  ? 4
                  : box.maxWidth >= 640
                  ? 3
                  : 2;
              final double width = (box.maxWidth - (columns - 1) * 10) / columns;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  for (final Widget child in children) SizedBox(width: width, child: child),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A KPI: loads its real number, tap to open the records
/// behind it.
class AdminKpiCard extends StatefulWidget {
  const AdminKpiCard({
    super.key,
    required this.label,
    required this.icon,
    required this.load,
    this.color = AdminColors.sky,
    this.onTap,
    this.note,
    this.records,
  });

  final String label;
  final IconData icon;
  final Future<num?> Function() load;
  final Color color;
  final VoidCallback? onTap;

  /// The records this number counts: tapping the card opens
  /// them (when it has no other [onTap]).
  final Query<Map<String, dynamic>>? records;

  /// Small text under the number (e.g. "since tracking began").
  final String? note;

  @override
  State<AdminKpiCard> createState() => _AdminKpiCardState();
}

class _AdminKpiCardState extends State<AdminKpiCard> {
  late Future<num?> _value = widget.load();

  void _retry() {
    setState(() {
      _value = widget.load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final Query<Map<String, dynamic>>? records = widget.records;
    final VoidCallback? onTap =
        widget.onTap ?? (records == null ? null : () => openAdminRecords(context, widget.label, records));
    return Material(
      color: AdminColors.card(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: _retry,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AdminColors.line(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: widget.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(widget.icon, color: widget.color, size: 18),
                  ),
                  const Spacer(),
                  if (onTap != null)
                    Icon(Icons.chevron_right_rounded, size: 18, color: AdminColors.muted(context)),
                ],
              ),
              const SizedBox(height: 10),
              FutureBuilder<num?>(
                future: _value,
                builder: (BuildContext context, AsyncSnapshot<num?> snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const SizedBox(
                      height: 30,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AdminSkeleton(width: 64, height: 22),
                      ),
                    );
                  }
                  final num? value = snap.data;
                  if (value == null) {
                    return SizedBox(
                      height: 30,
                      child: Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              context.tr('Not available'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AdminColors.muted(context)),
                            ),
                          ),
                          IconButton(
                            tooltip: context.tr('Try again'),
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            onPressed: _retry,
                            icon: const Icon(Icons.refresh_rounded),
                          ),
                        ],
                      ),
                    );
                  }
                  return Text(
                    adminNumber(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 26,
                      height: 1.15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                    ),
                  );
                },
              ),
              const SizedBox(height: 2),
              Text(
                context.tr(widget.label),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AdminColors.muted(context)),
              ),
              if (widget.note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    context.tr(widget.note!),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: AdminColors.muted(context)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A rounded panel with a title (charts, lists).
class AdminPanel extends StatelessWidget {
  const AdminPanel({super.key, required this.title, required this.child, this.trailing, this.subtitle, this.onTap});

  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;

  /// Opens the panel in full (e.g. a chart); shows an
  /// "open" icon in the corner.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget panel = _panel(context);
    if (onTap == null) return panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: Colors.transparent,
        child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onTap, child: panel),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: onTap == null ? 16 : 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AdminColors.card(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AdminColors.line(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(context.tr(title), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          context.tr(subtitle!),
                          style: TextStyle(fontSize: 12, color: AdminColors.muted(context)),
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
              if (onTap != null && trailing == null)
                Icon(Icons.open_in_full_rounded, size: 18, color: AdminColors.muted(context)),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class AdminChip extends StatelessWidget {
  const AdminChip(this.text, {super.key, this.color = AdminColors.sky, this.icon});

  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              context.tr(text),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

Color adminStatusColor(String status) => switch (status) {
  'active' => AdminColors.green,
  'restricted' => AdminColors.amber,
  'suspended' => AdminColors.amber,
  'inactive' => Colors.grey,
  'banned' || 'revoked' => AdminColors.red,
  'open' => AdminColors.amber,
  'resolved' => AdminColors.green,
  _ => Colors.grey,
};

/// Empty, error and "not tracked yet" messages.
class AdminMessage extends StatelessWidget {
  const AdminMessage({super.key, required this.icon, required this.title, this.body, this.onRetry});

  final IconData icon;
  final String title;
  final String? body;

  /// Shows a "Try again" button (for errors).
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 40, color: AdminColors.muted(context)),
          const SizedBox(height: 10),
          Text(context.tr(title), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
          if (body != null) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              context.tr(body!),
              textAlign: TextAlign.center,
              style: TextStyle(color: AdminColors.muted(context), fontSize: 13),
            ),
          ],
          if (onRetry != null) ...<Widget>[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(context.tr('Try again')),
            ),
          ],
        ],
      ),
    );
  }
}

/// A grey placeholder that gently pulses while data loads.
class AdminSkeleton extends StatefulWidget {
  const AdminSkeleton({super.key, this.width, this.height = 14, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  State<AdminSkeleton> createState() => _AdminSkeletonState();
}

class _AdminSkeletonState extends State<AdminSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: 0.45,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color base = Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black;
    return FadeTransition(
      opacity: _pulse,
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: base.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// Placeholder rows for a list that is loading.
class AdminSkeletonList extends StatelessWidget {
  const AdminSkeletonList({super.key, this.rows = 6, this.avatar = true});

  final int rows;
  final bool avatar;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (int i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: <Widget>[
                if (avatar) ...<Widget>[
                  const AdminSkeleton(width: 40, height: 40, radius: 20),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      FractionallySizedBox(widthFactor: i.isEven ? 0.55 : 0.7, child: const AdminSkeleton(height: 13)),
                      const SizedBox(height: 7),
                      FractionallySizedBox(widthFactor: i.isEven ? 0.8 : 0.4, child: const AdminSkeleton(height: 10)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Asks to confirm a sensitive action, with a reason.
/// Returns the reason, or null when cancelled.
Future<String?> adminConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool needsReason = true,
  Color color = AdminColors.red,
}) {
  final TextEditingController reason = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text(context.tr(title)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(context.tr(message)),
          if (needsReason) ...<Widget>[
            const SizedBox(height: 12),
            TextField(
              controller: reason,
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(
                labelText: context.tr('Reason (kept in the audit log)'),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(context.tr('Cancel'))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: color),
          onPressed: () {
            if (needsReason && reason.text.trim().isEmpty) return;
            Navigator.pop(dialogContext, reason.text.trim());
          },
          child: Text(context.tr(action)),
        ),
      ],
    ),
  ).whenComplete(reason.dispose);
}

void adminSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.tr(text))));
}

/// A refused action always shows the same neutral message.
String adminError(Object error) {
  if (error is AdminFailure) return error.message;
  final String text = error.toString();
  if (text.contains('not authorized') || text.contains('permission-denied')) {
    return 'You are not authorized to perform this action.';
  }
  return 'Something went wrong. Please try again.';
}

//===================================================
// CHARTS (drawn here, no extra package)
//===================================================

class AdminChartPoint {
  const AdminChartPoint(this.label, this.value);

  final String label;
  final double value;
}

/// Bars with their value on top; tap a bar to highlight it.
class AdminBarChart extends StatefulWidget {
  const AdminBarChart({super.key, required this.points, this.color = AdminColors.sky, this.height = 180});

  final List<AdminChartPoint> points;
  final Color color;
  final double height;

  @override
  State<AdminBarChart> createState() => _AdminBarChartState();
}

class _AdminBarChartState extends State<AdminBarChart> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    if (widget.points.isEmpty) {
      return const AdminMessage(icon: Icons.bar_chart_rounded, title: 'No data yet');
    }
    final double max = widget.points.map((AdminChartPoint p) => p.value).fold<double>(0, math.max);
    final TextStyle small = TextStyle(fontSize: 10.5, color: AdminColors.muted(context));
    return SizedBox(
      height: widget.height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          for (int i = 0; i < widget.points.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _selected = _selected == i ? null : i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        adminNumber(widget.points[i].value),
                        style: small.copyWith(
                          fontWeight: _selected == i ? FontWeight.w900 : FontWeight.w600,
                          color: _selected == i ? widget.color : null,
                        ),
                      ),
                      const SizedBox(height: 3),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 450),
                        curve: Curves.easeOutCubic,
                        height: max <= 0
                            ? 2
                            : math.max(2, (widget.height - 44) * widget.points[i].value / max),
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: <Color>[
                              widget.color.withValues(alpha: _selected == null || _selected == i ? 0.75 : 0.3),
                              widget.color.withValues(alpha: _selected == null || _selected == i ? 1 : 0.4),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.points[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: small,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A line with a soft fill under it.
class AdminLineChart extends StatelessWidget {
  const AdminLineChart({super.key, required this.points, this.color = AdminColors.sky, this.height = 170});

  final List<AdminChartPoint> points;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const AdminMessage(icon: Icons.show_chart_rounded, title: 'No data yet');
    }
    final TextStyle small = TextStyle(fontSize: 10.5, color: AdminColors.muted(context));
    return Column(
      children: <Widget>[
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _LinePainter(points, color, AdminColors.line(context), small),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            for (final AdminChartPoint point in points)
              Expanded(
                child: Text(point.label, textAlign: TextAlign.center, maxLines: 1, style: small),
              ),
          ],
        ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.points, this.color, this.grid, this.textStyle);

  final List<AdminChartPoint> points;
  final Color color;
  final Color grid;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final double max = points.map((AdminChartPoint p) => p.value).fold<double>(0, math.max);
    final double top = 16;
    final double usable = size.height - top - 4;
    final double slot = size.width / points.length;
    Offset at(int i) => Offset(
      slot * i + slot / 2,
      top + usable - (max <= 0 ? 0 : usable * points[i].value / max),
    );

    final Paint gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (int g = 0; g <= 3; g++) {
      final double y = top + usable * g / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final Path line = Path()..moveTo(at(0).dx, at(0).dy);
    for (int i = 1; i < points.length; i++) {
      final Offset a = at(i - 1);
      final Offset b = at(i);
      final double mid = (a.dx + b.dx) / 2;
      line.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    final Path fill = Path.from(line)
      ..lineTo(at(points.length - 1).dx, top + usable)
      ..lineTo(at(0).dx, top + usable)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[color.withValues(alpha: 0.35), color.withValues(alpha: 0.02)],
        ).createShader(Rect.fromLTWH(0, top, size.width, usable)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
    for (int i = 0; i < points.length; i++) {
      canvas.drawCircle(at(i), 3.4, Paint()..color = color);
      final TextPainter label = TextPainter(
        text: TextSpan(text: adminNumber(points[i].value), style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, at(i) - Offset(label.width / 2, label.height + 4));
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.points != points || old.color != color;
}

//===================================================
// LAST ACTIVE (live)
//
// "Online now" while the person has Nubify open on the
// screen; otherwise the date and time (Cairo) they last
// left the app. From userPresence (refreshed every minute
// while the app is open), else users.lastActiveAt.
//===================================================

class AdminLastActive extends StatelessWidget {
  const AdminLastActive({super.key, required this.uid, this.lastActiveAt, this.prefix = ''});

  final String uid;

  /// users/{uid}.lastActiveAt, when already read.
  final DateTime? lastActiveAt;

  /// Shown before it, e.g. "Joined: 05/12/2026   ·   ".
  final String prefix;

  static bool isOnline(Map<String, dynamic> presence, {DateTime? now}) {
    if (presence['online'] != true) return false;
    final Object? updated = presence['updatedAt'];
    if (updated is! Timestamp) return false;
    // Refreshed every 60 seconds while the app is open.
    return (now ?? DateTime.now()).difference(updated.toDate()).inSeconds <= 150;
  }

  /// The latest moment known for the person.
  static DateTime? lastSeen(Map<String, dynamic> presence, DateTime? lastActiveAt) {
    final Object? seen = presence['lastSeenAt'];
    final DateTime? fromPresence = seen is Timestamp ? seen.toDate() : null;
    if (fromPresence == null) return lastActiveAt;
    if (lastActiveAt == null) return fromPresence;
    return fromPresence.isAfter(lastActiveAt) ? fromPresence : lastActiveAt;
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle style = TextStyle(color: AdminColors.muted(context), fontSize: 12.5);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('userPresence').doc(uid).snapshots(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
        final Map<String, dynamic> presence = snap.data?.data() ?? const <String, dynamic>{};
        if (isOnline(presence)) {
          return Text.rich(
            TextSpan(
              style: style,
              children: <InlineSpan>[
                TextSpan(text: prefix),
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: EdgeInsets.only(right: 5),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: AdminColors.green, shape: BoxShape.circle),
                      child: SizedBox.square(dimension: 8),
                    ),
                  ),
                ),
                TextSpan(
                  text: context.tr('Online now'),
                  style: const TextStyle(color: AdminColors.green, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          );
        }
        final DateTime? seen = lastSeen(presence, lastActiveAt);
        return Text(
          '$prefix${context.tr('Last active')}: ${seen == null ? context.tr('not recorded yet') : adminDate(seen, withTime: true)}',
          style: style,
        );
      },
    );
  }
}

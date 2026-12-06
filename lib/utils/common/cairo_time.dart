//===================================================
// CAIRO TIME (Africa/Cairo)
//
// Nubify reports days in Cairo time, whatever time zone
// the phone itself is set to. Egypt is UTC+2, and UTC+3
// in summer: from the last Friday of April (00:00) to
// the end of the last Thursday of October (24:00). That
// is the rule in force since 2023, the same one the IANA
// time zone database uses, so the server (which works in
// "Africa/Cairo") and the app agree on every day.
//===================================================

abstract final class CairoTime {
  static String _two(int v) => v.toString().padLeft(2, '0');

  static DateTime _lastWeekday(int year, int month, int weekday) {
    // Day 0 of the next month is the last day of this one.
    DateTime day = DateTime.utc(year, month + 1, 0);
    while (day.weekday != weekday) {
      day = day.subtract(const Duration(days: 1));
    }
    return day;
  }

  /// How many hours Cairo is ahead of UTC at [instant].
  static int offsetHours(DateTime instant) {
    final DateTime t = instant.toUtc();
    if (t.year < 2023) return 2;
    // Summer time starts at 00:00 Cairo (22:00 UTC the day before)...
    final DateTime start = _lastWeekday(t.year, DateTime.april, DateTime.friday).subtract(const Duration(hours: 2));
    // ...and ends at 24:00 Cairo summer time (21:00 UTC that Thursday).
    final DateTime end = _lastWeekday(t.year, DateTime.october, DateTime.thursday).add(const Duration(hours: 21));
    return !t.isBefore(start) && t.isBefore(end) ? 3 : 2;
  }

  /// The Cairo wall clock at [instant]. The result is a UTC
  /// DateTime whose year, month, day, hour and minute read
  /// as Cairo time (use it for display and day keys only).
  static DateTime wallClock(DateTime instant) {
    final DateTime t = instant.toUtc();
    return t.add(Duration(hours: offsetHours(t)));
  }

  /// The Cairo day of [instant], as "2026-12-06".
  static String dayKey(DateTime instant) {
    final DateTime c = wallClock(instant);
    return '${c.year}-${_two(c.month)}-${_two(c.day)}';
  }

  /// The real moment Cairo's day began, [daysAgo] days
  /// before the Cairo day of [instant].
  static DateTime startOfDay(DateTime instant, {int daysAgo = 0}) {
    final DateTime c = wallClock(instant);
    return fromWall(c.year, c.month, c.day - daysAgo);
  }

  /// The real moment Cairo's month began, [monthsAgo]
  /// months before the Cairo month of [instant].
  static DateTime startOfMonth(DateTime instant, {int monthsAgo = 0}) {
    final DateTime c = wallClock(instant);
    return fromWall(c.year, c.month - monthsAgo, 1);
  }

  /// The real moment the Cairo clock first reads
  /// [year]-[month]-[day] 00:00 (out-of-range months and
  /// days roll over, like DateTime does).
  static DateTime fromWall(int year, int month, int day) {
    final DateTime wall = DateTime.utc(year, month, day);
    final DateTime summer = wall.subtract(const Duration(hours: 3));
    if (offsetHours(summer) == 3) return summer;
    // Winter, or the night summer time begins (00:00 is
    // skipped, so the day starts at the jump).
    return wall.subtract(const Duration(hours: 2));
  }
}

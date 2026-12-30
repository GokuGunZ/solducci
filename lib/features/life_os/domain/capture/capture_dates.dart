/// The dates of the capture syntax (`^domani`, `^ven`, `^+3g`, `^2027-01`).
///
/// Pure. Relative dates are counted from the day of `now`; the result is a
/// date without time.
class CaptureDates {
  const CaptureDates._();

  static const _weekdays = {
    'lun': DateTime.monday,
    'lunedi': DateTime.monday,
    'mar': DateTime.tuesday,
    'martedi': DateTime.tuesday,
    'mer': DateTime.wednesday,
    'mercoledi': DateTime.wednesday,
    'gio': DateTime.thursday,
    'giovedi': DateTime.thursday,
    'ven': DateTime.friday,
    'venerdi': DateTime.friday,
    'sab': DateTime.saturday,
    'sabato': DateTime.saturday,
    'dom': DateTime.sunday,
    'domenica': DateTime.sunday,
  };

  static final _relative = RegExp(r'^\+(\d{1,3})([gdsmw])$');
  static final _isoDay = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');
  static final _isoMonth = RegExp(r'^(\d{4})-(\d{1,2})$');
  static final _dayMonth = RegExp(r'^(\d{1,2})/(\d{1,2})(?:/(\d{4}))?$');

  /// Whether [raw] (what follows `^`) is a date this syntax knows.
  static bool isDate(String raw) => parse(raw, DateTime(2000)) != null;

  /// The date [raw] stands for, or null when it is not one.
  ///
  /// - `oggi`, `domani`, `dopodomani`;
  /// - a weekday (`ven`, `venerdì`): the next one, never today;
  /// - `+3g` days, `+2s` weeks, `+1m` months;
  /// - `2027-01-15`; `2027-01` is the last day of that month (a deadline);
  /// - `15/01` (the next one) or `15/01/2027`.
  static DateTime? parse(String raw, DateTime now) {
    final text = _fold(raw.trim().toLowerCase());
    if (text.isEmpty) return null;
    final today = DateTime(now.year, now.month, now.day);

    switch (text) {
      case 'oggi':
        return today;
      case 'domani':
        return _addDays(today, 1);
      case 'dopodomani':
        return _addDays(today, 2);
    }

    final weekday = _weekdays[text];
    if (weekday != null) {
      var delta = (weekday - today.weekday) % 7;
      if (delta == 0) delta = 7;
      return _addDays(today, delta);
    }

    final relative = _relative.firstMatch(text);
    if (relative != null) {
      final n = int.parse(relative[1]!);
      return switch (relative[2]) {
        'g' || 'd' => _addDays(today, n),
        's' || 'w' => _addDays(today, 7 * n),
        _ => _addMonths(today, n),
      };
    }

    final isoDay = _isoDay.firstMatch(text);
    if (isoDay != null) {
      return _valid(int.parse(isoDay[1]!), int.parse(isoDay[2]!), int.parse(isoDay[3]!));
    }

    final isoMonth = _isoMonth.firstMatch(text);
    if (isoMonth != null) {
      final month = int.parse(isoMonth[2]!);
      if (month < 1 || month > 12) return null;
      return DateTime(int.parse(isoMonth[1]!), month + 1, 0);
    }

    final dayMonth = _dayMonth.firstMatch(text);
    if (dayMonth != null) {
      final day = int.parse(dayMonth[1]!);
      final month = int.parse(dayMonth[2]!);
      final year = dayMonth[3];
      if (year != null) return _valid(int.parse(year), month, day);
      final thisYear = _valid(today.year, month, day);
      if (thisYear == null) return _valid(today.year + 1, month, day);
      return thisYear.isBefore(today) ? _valid(today.year + 1, month, day) : thisYear;
    }
    return null;
  }

  /// The day [raw] stands for when it is about something that has happened: a
  /// weekday is the last one, never today, and `15/01` the last one too.
  static DateTime? parsePast(String raw, DateTime now) {
    final text = _fold(raw.trim().toLowerCase());
    final today = DateTime(now.year, now.month, now.day);
    switch (text) {
      case 'oggi':
        return today;
      case 'ieri':
        return _addDays(today, -1);
      case 'altroieri' || 'l\'altroieri' || 'l’altroieri':
        return _addDays(today, -2);
    }

    final weekday = _weekdays[text];
    if (weekday != null) {
      final delta = (today.weekday - weekday) % 7;
      return _addDays(today, delta == 0 ? -7 : -delta);
    }

    final isoDay = _isoDay.firstMatch(text);
    if (isoDay != null) {
      return _valid(int.parse(isoDay[1]!), int.parse(isoDay[2]!), int.parse(isoDay[3]!));
    }

    final dayMonth = _dayMonth.firstMatch(text);
    if (dayMonth == null) return null;
    final day = int.parse(dayMonth[1]!);
    final month = int.parse(dayMonth[2]!);
    final year = dayMonth[3];
    if (year != null) return _valid(int.parse(year), month, day);
    final thisYear = _valid(today.year, month, day);
    return thisYear == null || thisYear.isAfter(today)
        ? _valid(today.year - 1, month, day)
        : thisYear;
  }

  /// To say it in few letters: `Oggi`, `Domani`, `ven 2/1`.
  static String label(DateTime day, DateTime now) {
    if (day == DateTime(now.year, now.month, now.day)) return 'Oggi';
    if (day == DateTime(now.year, now.month, now.day + 1)) return 'Domani';
    const names = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];
    return '${names[day.weekday - 1]} ${day.day}/${day.month}'
        '${day.year == now.year ? '' : '/${day.year}'}';
  }

  /// `2027-01-15`, the way dates are stored in properties.
  static String format(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static DateTime _addDays(DateTime day, int n) => DateTime(day.year, day.month, day.day + n);

  static DateTime _addMonths(DateTime day, int n) {
    final lastDay = DateTime(day.year, day.month + n + 1, 0).day;
    return DateTime(day.year, day.month + n, day.day > lastDay ? lastDay : day.day);
  }

  static DateTime? _valid(int year, int month, int day) {
    if (month < 1 || month > 12 || day < 1) return null;
    final date = DateTime(year, month, day);
    return date.month == month && date.day == day ? date : null;
  }

  static String _fold(String text) => text
      .replaceAll('ì', 'i')
      .replaceAll('í', 'i')
      .replaceAll('è', 'e')
      .replaceAll('é', 'e');
}

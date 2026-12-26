/// Converts ASCII digits in [value] to Persian digits.
String faDigits(Object? value) {
  final s = (value ?? '').toString();
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x30 && r <= 0x39) {
      b.writeCharCode(0x06F0 + (r - 0x30));
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

const List<String> jalaliMonthNames = [
  'فروردین',
  'اردیبهشت',
  'خرداد',
  'تیر',
  'مرداد',
  'شهریور',
  'مهر',
  'آبان',
  'آذر',
  'دی',
  'بهمن',
  'اسفند',
];

/// Gregorian -> Jalali (Solar Hijri). Returns [year, month, day].
List<int> gregorianToJalali(int gy, int gm, int gd) {
  const gDM = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
  final gy2 = gm > 2 ? gy + 1 : gy;
  var days =
      355666 +
      (365 * gy) +
      ((gy2 + 3) ~/ 4) -
      ((gy2 + 99) ~/ 100) +
      ((gy2 + 399) ~/ 400) +
      gd +
      gDM[gm - 1];
  var jy = -1595 + (33 * (days ~/ 12053));
  days %= 12053;
  jy += 4 * (days ~/ 1461);
  days %= 1461;
  if (days > 365) {
    jy += (days - 1) ~/ 365;
    days = (days - 1) % 365;
  }
  int jm;
  int jd;
  if (days < 186) {
    jm = 1 + days ~/ 31;
    jd = 1 + days % 31;
  } else {
    jm = 7 + (days - 186) ~/ 30;
    jd = 1 + (days - 186) % 30;
  }
  return [jy, jm, jd];
}

String formatJalaliDate(DateTime d) {
  final l = d.toLocal();
  final j = gregorianToJalali(l.year, l.month, l.day);
  return '${faDigits(j[2])} ${jalaliMonthNames[j[1] - 1]} ${faDigits(j[0])}';
}

String formatClock(DateTime d) {
  final l = d.toLocal();
  final h = l.hour.toString().padLeft(2, '0');
  final m = l.minute.toString().padLeft(2, '0');
  return faDigits('$h:$m');
}

/// "امروز" / "دیروز" / Jalali date.
String formatDayLabel(DateTime d, {DateTime? now}) {
  final n = (now ?? DateTime.now()).toLocal();
  final l = d.toLocal();
  final a = DateTime(l.year, l.month, l.day);
  final b = DateTime(n.year, n.month, n.day);
  final diff = b.difference(a).inDays;
  if (diff == 0) return 'امروز';
  if (diff == 1) return 'دیروز';
  return formatJalaliDate(d);
}

/// Parses an integer typed with Persian/Arabic or ASCII digits (and any minus sign).
/// Returns null when the text is not a number; empty text is also null.
int? parseIntFa(String input) {
  final b = StringBuffer();
  for (final r in input.runes) {
    if (r >= 0x30 && r <= 0x39) {
      b.writeCharCode(r);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + (r - 0x06F0));
    } else if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + (r - 0x0660));
    } else if (r == 0x2D ||
        r == 0x2212 ||
        r == 0x2013 ||
        r == 0x2014 ||
        r == 0xFF0D) {
      b.write('-');
    } else if (r == 0x20 || r == 0x200C || r == 0x200E || r == 0x200F) {
      continue;
    } else {
      return null;
    }
  }
  final t = b.toString();
  if (t.isEmpty || t == '-') return null;
  return int.tryParse(t);
}

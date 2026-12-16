import 'dart:math' as math;

import 'package:intl/intl.dart';

/// Utilitas angka & uang. Pembulatan selalu setengah ke atas (half-up) untuk nilai positif.
class Money {
  static int percentOf(int amount, int bp) => (amount * bp + kBpHalf) ~/ kBpBase;
  static const int kBpBase = 10000;
  static const int kBpHalf = 5000;

  static int roundDiv(int numerator, int denominator) {
    if (denominator == 0) return 0;
    final sign = (numerator < 0) != (denominator < 0) ? -1 : 1;
    final n = numerator.abs();
    final d = denominator.abs();
    return sign * ((n * 2 + d) ~/ (d * 2));
  }

  static int applyRate(int amount, int rateBp) => roundDiv(amount * rateBp, kBpBase);

  static String format(int cents, {String symbol = 'Rp', bool decimals = false}) {
    final neg = cents < 0;
    final abs = cents.abs();
    final whole = abs ~/ 100;
    final frac = abs % 100;
    final s = NumberFormat.decimalPattern('id_ID').format(whole);
    final body = decimals ? '$s,${frac.toString().padLeft(2, '0')}' : s;
    return '${neg ? '-' : ''}$symbol $body';
  }

  static String plain(int cents) {
    final abs = cents.abs();
    return '${cents < 0 ? '-' : ''}${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }

  static int? parse(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return (value * 100).round();
    var s = value.toString().trim();
    if (s.isEmpty) return null;
    s = s.replaceAll(RegExp(r'[^0-9,.\-]'), '');
    if (s.contains(',') && s.contains('.')) {
      // 1.234,56 (Indonesia) atau 1,234.56 (Inggris)
      if (s.lastIndexOf(',') > s.lastIndexOf('.')) {
        s = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else if (s.contains(',')) {
      final parts = s.split(',');
      s = parts.length == 2 && parts[1].length <= 2 ? s.replaceAll(',', '.') : s.replaceAll(',', '');
    } else if (s.split('.').length > 2) {
      s = s.replaceAll('.', '');
    }
    final d = double.tryParse(s);
    return d == null ? null : (d * 100).round();
  }

  static int parseOrZero(Object? value) => parse(value) ?? 0;
}

class Qty {
  static int? parse(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.round();
    final s = value.toString().trim().replaceAll(',', '.');
    final d = double.tryParse(s);
    return d?.round();
  }

  static int parseOrZero(Object? value) => parse(value) ?? 0;
  static String format(int qty) => NumberFormat.decimalPattern('id_ID').format(qty);
}

class Dates {
  static const jakartaOffset = Duration(hours: 7);
  static final _date = DateFormat('yyyy-MM-dd');
  static final _dateTime = DateFormat('yyyy-MM-dd HH:mm:ss');
  static final _display = DateFormat('dd/MM/yyyy');
  static final _displayTime = DateFormat('dd/MM/yyyy HH:mm');
  static final _time = DateFormat('HH:mm');
  static final _month = DateFormat('MMM yyyy');

  /// Waktu lokal bisnis (Asia/Jakarta, UTC+7 tanpa DST) sebagai DateTime lokal,
  /// sehingga perbandingan dengan hasil `DateTime.tryParse` string tersimpan konsisten.
  static DateTime now() {
    final w = DateTime.now().toUtc().add(jakartaOffset);
    return DateTime(w.year, w.month, w.day, w.hour, w.minute, w.second, w.millisecond, w.microsecond);
  }
  static DateTime? parseDate(String? s) => s == null ? null : DateTime.tryParse(s);
  static String date(DateTime d) => _date.format(d);
  static String dateTime(DateTime d) => _dateTime.format(d);
  static String today() => date(now());
  static String display(DateTime? d) => d == null ? '-' : _display.format(d);
  static String displayStr(String? s) => display(parseDate(s));
  static String displayTime(DateTime? d) => d == null ? '-' : _displayTime.format(d);
  static String displayTimeStr(String? s) => displayTime(parseDate(s));
  static String time(DateTime d) => _time.format(d);
  static String monthLabel(DateTime d) => _month.format(d);

  static DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59);
  static DateTime startOfWeek(DateTime d) {
    final s = startOfDay(d);
    return s.subtract(Duration(days: s.weekday - 1));
  }
  static DateTime startOfMonth(DateTime d) => DateTime(d.year, d.month, 1);
  static DateTime startOfYear(DateTime d) => DateTime(d.year, 1, 1);

  static String addDays(int days) => date(startOfDay(now()).add(Duration(days: days)));

  static List<String> lastNDates(int n) {
    final t = startOfDay(now());
    return List.generate(n, (i) => date(t.subtract(Duration(days: n - 1 - i))));
  }
}

int clampInt(int value, int min, int max) => math.min(math.max(value, min), max);
int maxInt(int a, int b) => a > b ? a : b;
int minInt(int a, int b) => a < b ? a : b;

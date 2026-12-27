import 'dart:convert';
import 'database_service.dart';
import 'routine_store.dart';

class DayContext {
  static final _start = RegExp(r'^(clear )?context +', caseSensitive: false);
  static final _period = RegExp(
    r' +((?:from \d{4}-\d\d-\d\d to )?\d{4}-\d\d-\d\d|today|tomorrow|daily|weekdays|weekends|every (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))$',
    caseSensitive: false);
  static const _week = ['monday','tuesday','wednesday','thursday','friday','saturday','sunday'];
  static bool accepts(String text) => _start.hasMatch(text);
  static const _key = 'day.context.v1';
  static Future<List> _read() async =>
      jsonDecode(await DatabaseService().getSetting(_key) ?? '[]') as List;

  static void change(List rows, String text, DateTime now) {
    const error = FormatException('Try “Context Work: WFH weekdays” or “Clear context Work weekdays”.');
    final when = _period.firstMatch(text);
    if (when == null) throw error;
    final clear = text.toLowerCase().startsWith('clear ');
    final pair = text.substring(0, when.start).replaceFirst(_start, '').split(':').map((s) => s.trim()).toList();
    if (pair.length != (clear ? 1 : 2) || pair.any((s) => s.isEmpty || s.length > 64)) throw error;
    var period = when[1]!.toLowerCase();
    if (period == 'today' || period == 'tomorrow') {
      period = dayKey(DateTime(now.year, now.month, now.day + (period == 'today' ? 0 : 1)));
    }
    if (period.contains('-')) {
      final dates = period.replaceFirst('from ', '').split(' to ');
      if (dates.any((s) => dayKey(DateTime.parse(s)) != s) || dates.first.compareTo(dates.last) > 0) {
        throw const FormatException('Check the dates and use YYYY-MM-DD.');
      }
    }
    rows.removeWhere((r) => r['label'].toLowerCase() == pair.first.toLowerCase() && r['period'] == period);
    if (!clear) rows.add({'label':pair.first,'value':pair.last,'period':period});
  }

  static Future<void> save(String text, DateTime now) async {
    final rows = await _read();
    change(rows, text, now);
    await DatabaseService().setSetting(_key, jsonEncode(rows));
  }

  static List<String> resolve(List rows, DateTime day) {
    final date = dayKey(day);
    final result = <String,String>{};
    final ranks = <String,int>{};
    for (final r in rows) {
      final String p = r['period'];
      final String key = r['label'].toLowerCase();
      final rank = p == date ? 4 :
          p.startsWith('from ') && date.compareTo(p.substring(5,15)) >= 0 && date.compareTo(p.substring(19)) <= 0 ? 3 :
          p == 'every '+_week[day.weekday-1] ? 2 :
          p == (day.weekday < 6 ? 'weekdays' : 'weekends') ? 1 : p == 'daily' ? 0 : -1;
      if (rank >= 0 && rank >= (ranks[key] ?? 0)) {
        ranks[key] = rank;
        result[key] = r['label'] + ' · ' + r['value'];
      }
    }
    return result.values.toList();
  }

  static Future<List<String>> forDay(DateTime day) async {
    final db = DatabaseService();
    final legacy = await db.getDayWeather(day);
    return [...resolve(await _read(), day), for (final tag in await db.getWeatherTags())
      if (legacy?.activeTagIds.contains(tag.id) ?? tag.matches(day)) tag.name];
  }
}

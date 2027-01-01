import 'package:sqflite/sqflite.dart';
import 'routine_store.dart';

/// Redscarf's first chat of the day follows the local calendar, not a 24h timer.
class Greetings {
  static const _name = 'crew.nickname';
  static const _enabled = 'crew.greetings';
  static const _last = 'crew.lastGreeting';

  static String message(DateTime now, String name) {
    if (now.month == 1 && now.day == 1) {
      return 'Happy New Year, $name! 🎉 I’m glad we’re starting ${now.year} together. Let’s take it one day at a time.';
    }
    final opening = switch (now.hour) {
      < 5 => 'Hey, $name! Up late or up early?',
      < 12 => 'Morning, $name!',
      < 17 => 'Hey, $name! How’s your day going?',
      < 22 => 'Evening, $name!',
      _ => 'Hey, $name! Still up?',
    };
    final day = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(2020)).inDays;
    const lines = [
      'What’s on your mind?',
      'Want to plan a little time for yourself?',
      'I’ve got my eye on the clock. What’s first?',
      'What would make today a good day?',
      'Got anything you’d like me to remember?',
      'Shall we start with something easy?',
      'What are we up to today?',
    ];
    if (now.hour < 5 || now.hour >= 22) return opening;
    if (now.hour >= 17) {
      return '$opening ${day.isEven ? 'How did today go?' : 'Want to make a little plan for tomorrow?'}';
    }
    if (now.hour >= 12) {
      return day.isEven
          ? opening
          : 'Hey, $name! Got any plans for this afternoon?';
    }
    return '$opening ${lines[day % lines.length]}';
  }

  static final _validName = RegExp(
    r"^\p{L}[\p{L}\p{M}]*(?:[ .’'-][\p{L}\p{M}]+)*$",
    unicode: true,
  );

  static String cleanName(String value) {
    final name = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.runes.length > 40 || !_validName.hasMatch(name)) {
      throw const FormatException(
        'Try /name followed by a first name or nickname.',
      );
    }
    return name;
  }

  static String? introduction(String text) {
    final match = RegExp(
      r'^(?:my name is|call me)\s+(.+?)\s*[.!]?$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    if (match == null) return null;
    final name = match[1]!;
    if (RegExp(
          r'\b(today|tomorrow|tonight|at|in|on|every|later|after|before|back|next|when|please|now|monday|tuesday|wednesday|thursday|friday|saturday|sunday|daily|morning|evening|noon|midnight)\b',
          caseSensitive: false,
        ).hasMatch(name) ||
        !_validName.hasMatch(name) ||
        name.split(' ').length > 3)
      return null;
    return cleanName(name);
  }

  static bool isHello(String text) => RegExp(
    r'^(hi|hello|hey|thanks|thank you|good morning|good evening|good afternoon|happy new year)(?:,? redscarf)?[.!?]*$',
    caseSensitive: false,
  ).hasMatch(text);

  static Future<String?> _read(Transaction tx, String key) async {
    final rows = await tx.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  static Future<void> _set(Transaction tx, String key, String value) async {
    await tx.insert('app_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<String> reply(
    Transaction tx,
    String text,
    DateTime now, {
    String? name,
    String? toggle,
  }) async {
    if (toggle != null) {
      final choice = toggle.toLowerCase();
      if (choice != 'on' && choice != 'off') {
        throw const FormatException('Try /greetings on or /greetings off.');
      }
      await _set(tx, _enabled, choice);
      if (choice == 'off') return 'Got it. I’ll wait for you to say hi.';
      if (await _read(tx, _name) == null)
        return 'What should I call you? Try /name Sam.';
      return 'I’ll say hi the first time you open chat each day.';
    }
    if (name != null) {
      final nickname = cleanName(name);
      await _set(tx, _name, nickname);
      if (await _read(tx, _last) == dayKey(now)) return 'Got it, $nickname!';
      await _set(tx, _last, dayKey(now));
      return message(now, nickname);
    }
    final nickname = await _read(tx, _name);
    final address = nickname == null ? '' : ', $nickname';
    if (text.toLowerCase().startsWith('thank')) return 'Anytime$address!';
    if (text.toLowerCase().startsWith('happy new year')) {
      return 'Happy New Year to you too$address! 🎉';
    }
    return nickname == null
        ? 'Hey! What should I call you? Try /name Sam.'
        : 'Hey$address! What’s up?';
  }

  /// The caller inserts the chat row in this transaction. A failed write rolls
  /// back the date too, so a later opening can retry.
  static Future<String?> take(Transaction tx, DateTime now) async {
    final today = dayKey(now);
    if (await _read(tx, _last) == today || await _read(tx, _enabled) == 'off')
      return null;
    final name = await _read(tx, _name);
    if (name == null || name.isEmpty) return null;
    await _set(tx, _last, today);
    return message(now, name);
  }
}

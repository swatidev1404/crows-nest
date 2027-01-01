import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'crew_language.dart';
import 'routine_store.dart';

/// Only the activity label comes from Gemma. Times, recurrence and duration
/// must come from the user's words, even when a model invents a different time.
class GemmaPlanner {
  static const channel = MethodChannel('crows_nest/gemma');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<String?> _generate(String prompt) async {
    if (!supported) return null;
    try {
      return await channel
          .invokeMethod<String>('draft', prompt)
          .timeout(const Duration(seconds: 45));
    } on MissingPluginException {
      return null;
    } on PlatformException {
      throw const FormatException(
        'Gemma is unavailable. Try “Read tomorrow at 7 pm” or turn Gemma off in Settings.',
      );
    } on TimeoutException {
      throw const FormatException(
        'Gemma took too long. Try “Read tomorrow at 7 pm”.',
      );
    }
  }

  static final _unsupported = RegExp(
    r"\b(cancel|delete|remove|reschedule|move|skip|never|don’t|don't|not|except|until|before|after|instead|nahi|mat|every (?:\w+ )?(?:hours?|minutes?|mins?)|har (?:\w+ )?(?:ghante|minute))\b",
    caseSensitive: false,
  );
  static final _period = RegExp(
    r'\b(morning|evening|afternoon|night|tonight|subah|shaam|sham|raat)\b',
  );
  static final _hour = RegExp(
    r'\b(\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)(?::(\d\d))?\b(?!\s*(?:min|hour|hr|am|pm)|:)',
  );
  static const _numbers = [
    'zero',
    'one',
    'two',
    'three',
    'four',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
    'ten',
    'eleven',
    'twelve',
  ];

  static String? _normalize(String input) {
    var text = input.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (_unsupported.hasMatch(text)) return null;
    text = text
        .replaceAll(RegExp(r'\bkal\b'), 'tomorrow')
        .replaceAll(RegExp(r'\baaj\b'), 'today')
        .replaceAll(RegExp(r'\b(roz|har din)\b'), 'daily')
        .replaceAll(
          RegExp(r'\b(?:every|each) (?=morning|evening|afternoon|night)'),
          'daily ',
        )
        .replaceAll(RegExp(r'\bthis (?=morning|evening|afternoon)'), 'today ')
        .replaceAll(RegExp(r'\btonight\b'), 'today evening')
        .replaceAll(RegExp(r'\bbaj[eay]\b'), '')
        .replaceFirstMapped(
          RegExp(r'^block (half an hour|\d+ (?:minutes?|hours?))\b'),
          (m) => 'for ${m[1]}',
        );
    final periods = _period.allMatches(text);
    if (periods.length > 1) return null;
    if (periods.isEmpty) return text;
    final period = periods.single[0]!;
    final pm = !['morning', 'subah'].contains(period);
    text = text.replaceFirst(_period, ' ');
    final clocks = _hour.allMatches(text);
    if (clocks.isEmpty) {
      if (!text.contains(RegExp(pm ? r'\d\s*pm\b' : r'\d\s*am\b'))) return null;
    } else {
      if (clocks.length != 1) return null;
      final clock = clocks.single;
      final hour = int.tryParse(clock[1]!) ?? _numbers.indexOf(clock[1]!);
      if (hour < 1 || hour > 12) return null;
      text = text.replaceRange(
        clock.start,
        clock.end,
        '$hour:${clock[2] ?? "00"} ${pm ? "pm" : "am"}',
      );
    }
    return text;
  }

  static Future<CalendarRoutine?> propose(
    String command,
    DateTime now, {
    Future<String?> Function(String)? generate,
  }) async {
    if (command.length > 512 || (generate == null && !supported)) return null;
    final normalized = _normalize(command);
    if (normalized == null) return null;
    final slot = CrewLanguage.parse(normalized, now);
    if (slot == null) return null;
    final date = slot.effective;
    final start = DateTime(date.year, date.month, date.day, 0, slot.minute);
    if (!start.isAfter(now)) return null;
    final prompt =
        '''Extract the activity name from the reminder below. Output just its short title in English. Leave out time, date, duration, and instructions. Return NONE if no activity.
Reminder: ${jsonEncode(slot.title)}
Title:
''';
    final answer = await (generate ?? _generate)(prompt);
    if (answer == null) return null;
    final title = answer
        .trim()
        .replaceAll(RegExp(r'^"|"$'), '')
        .replaceFirst(RegExp(r'\s+yaad dilana[.!]?$', caseSensitive: false), '')
        .trim();
    if (title.isEmpty ||
        title.length > 100 ||
        RegExp(
          r'[\x00-\x1f{}`<>]|\d:\d|\b(none|null|reminder|remind me|today|tomorrow|daily|weekly|saved|cancelled)\b',
          caseSensitive: false,
        ).hasMatch(title)) {
      throw const FormatException(
        'Gemma couldn’t identify one activity. Try “Read tomorrow at 7 pm”.',
      );
    }
    return CalendarRoutine(
      '',
      title,
      date,
      slot.cadence,
      slot.minute,
      slot.duration,
    );
  }
}

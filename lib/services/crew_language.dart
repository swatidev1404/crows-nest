import 'routine_store.dart';

/// Local English commands. Return a proposal only, never write a schedule.
class CrewLanguage {
  static final _spaces = RegExp(r'\s+');
  static final _prefix = RegExp(
    r'^(?:(?:can|could|would) you )?(?:please )?(?:remind me to|schedule|add|plan|set a reminder to) ',
    caseSensitive: false,
  );
  static final _when = RegExp(
    r'\b(day after tomorrow|today|tomorrow|daily|weekdays|weekly|fortnightly|monthly|yearly|every (?:day|weekday|week|two weeks|2 weeks|month|year)|(?:(?:on|every|next) )?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))\b',
    caseSensitive: false,
  );
  static final _clock = RegExp(
    r'\b(at )?(?:(noon|midnight)|(\d{1,2})(?::(\d{2}))?(?:\s*([ap])\.?\s*m\.?)?)(?![\w:.])',
    caseSensitive: false,
  );
  static final _length = RegExp(
    r'\bfor (\d{1,4}|an?|half an) *(minutes?|mins?|hours?|hrs?)\b',
    caseSensitive: false,
  );
  static final _relative = RegExp(
    r'\bin (\d{1,4}) *(minutes?|mins?|hours?|hrs?)\b',
    caseSensitive: false,
  );
  static final _extra = RegExp(
    r'\b(every|except|until|starting|instead|before|after|cancel|delete|reschedule|move|skip|not|never|tonight|morning|evening|afternoon|at \d|for \d|in \d)\b',
    caseSensitive: false,
  );
  static const _days = [
    'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday',
  ];
  static const _aliases = {
    'every day': 'daily', 'every weekday': 'weekdays',
    'every week': 'weekly', 'every two weeks': 'fortnightly',
    'every 2 weeks': 'fortnightly', 'every month': 'monthly',
    'every year': 'yearly',
  };

  static String? agenda(String command) {
    final query = command.trim().toLowerCase().replaceAll('’', "'")
        .replaceFirst(RegExp(r'[?!.]+$'), '').replaceAll(_spaces, ' ');
    if (query == 'my day') return 'today';
    return RegExp(
      r"^(?:(?:what's on|what is on|what do i have|what did i do|show me|what's planned for|what's on my schedule for|show my schedule for) )?(today|tomorrow|yesterday)$",
    ).firstMatch(query)?[1];
  }

  static CalendarRoutine? parse(String command, DateTime now) {
    if (command.length > 512) return null;
    var text = command.trim().replaceAll(_spaces, ' ')
        .replaceFirst(RegExp(r'[.!?]+$'), '').replaceFirst(_prefix, '');
    var duration = 30;
    final length = _length.firstMatch(text);
    if (length != null) {
      final count = length[1]!.toLowerCase();
      final hours = length[2]!.toLowerCase().startsWith('h');
      if (count == 'half an' && !hours) return null;
      duration = count == 'half an' ? 30 : (int.tryParse(count) ?? 1) * (hours ? 60 : 1);
      text = text.replaceFirst(_length, '').trim();
    }
    var cadence = Cadence.once;
    var date = DateTime(now.year, now.month, now.day);
    DateTime plus(int days) => DateTime(now.year, now.month, now.day + days);
    late int minute;
    final relative = _relative.firstMatch(text);
    if (relative != null) {
      final delay = int.parse(relative[1]!) *
          (relative[2]!.toLowerCase().startsWith('h') ? 60 : 1);
      if (delay == 0) return null;
      final start = now.add(Duration(minutes: delay));
      date = DateTime(start.year, start.month, start.day);
      minute = start.hour * 60 + start.minute;
      text = text.replaceFirst(_relative, '');
    } else {
      final when = _when.firstMatch(text);
      if (when == null) return null;
      final token = when[0]!.toLowerCase();
      final weekday = _days.indexOf(token.split(' ').last);
      if (weekday >= 0) {
        final offset = (weekday + 1 - now.weekday) % 7;
        date = plus(offset == 0 && token.startsWith('next ') ? 7 : offset);
        if (token.startsWith('every ')) cadence = Cadence.weekly;
      } else if (token.endsWith('tomorrow')) {
        date = plus(token == 'tomorrow' ? 1 : 2);
      } else if (token != 'today') {
        cadence = Cadence.values.byName(_aliases[token] ?? token);
      }
      text = text.replaceFirst(_when, ' ').replaceAll(_spaces, ' ').trim();
      final clocks = _clock.allMatches(text).where((m) =>
          m[1] != null || m[2] != null || m[4] != null || m[5] != null);
      if (clocks.length != 1) return null;
      final clock = clocks.single;
      var hour = int.tryParse(clock[3] ?? '') ??
          (clock[2]?.toLowerCase() == 'noon' ? 12 : 0);
      final minutes = int.parse(clock[4] ?? '0');
      if (hour > 23 || minutes > 59) return null;
      if (clock[5] != null) {
        if (hour < 1 || hour > 12) return null;
        hour = hour % 12 + (clock[5]!.toLowerCase() == 'p' ? 12 : 0);
      }
      minute = hour * 60 + minutes;
      text = text.replaceRange(clock.start, clock.end, '');
      if (cadence != Cadence.once && date == plus(0) &&
          minute <= now.hour * 60 + now.minute &&
          (weekday >= 0 || cadence == Cadence.daily || cadence == Cadence.weekdays)) {
        date = plus(weekday >= 0 ? 7 : 1);
      }
      if (cadence == Cadence.weekdays && date.weekday > 5) {
        date = DateTime(date.year, date.month, date.day + 8 - date.weekday);
      }
    }
    final title = text.replaceAll(_spaces, ' ').trim()
        .replaceAll(RegExp(r'^[, ]+|[, ]+$'), '').replaceFirst(_prefix, '').trim();
    if (title.isEmpty || duration < 1 || minute + duration > 1440 ||
        _when.hasMatch(title) || _extra.hasMatch(title) ||
        _length.hasMatch(title) || _relative.hasMatch(title)) return null;
    return CalendarRoutine('', title, date, cadence, minute, duration);
  }
  static CalendarRoutine onDay(String command, DateTime date, CalendarRoutine? original) {
    final parsed = parse('$command today', date);
    if (parsed == null || parsed.effective != date || _relative.hasMatch(command)) {
      throw const FormatException('Use a name and time, like “Read at 7 pm for 20 min”.');
    }
    return CalendarRoutine(original?.id ?? '', parsed.title, date,
        original?.cadence ?? Cadence.once, parsed.minute, parsed.duration);
  }

  static ({Set<int> days, int minute, int duration}) repeatSpec(String text, int length) {
    const error = FormatException('Try “Mon, Wed, Fri at 7 pm for 20 min”.');
    final parts = text.toLowerCase().split(' at ');
    if (parts.length != 2) throw error;
    final days = <int>{};
    for (final word in parts.first.split(RegExp(r'[,\s]+'))) {
      if (word == 'and') continue;
      final i = _days.indexWhere((d) => word == d || word == d.substring(0,3));
      if (i < 0) throw error;
      days.add(i+1);
    }
    final duration = _length.hasMatch(parts.last) ? '' : ' for $length min';
    final parsed = parse('Repeat today at ${parts.last}$duration', DateTime.now());
    if (parsed == null || parsed.title != 'Repeat' || days.isEmpty) throw error;
    return (days: days, minute: parsed.minute, duration: parsed.duration);
  }
}

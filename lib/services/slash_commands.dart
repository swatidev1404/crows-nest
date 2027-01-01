import 'activity_log.dart';
import 'crew_language.dart';
import 'day_context.dart';
import 'routine_store.dart';

enum Argument { none, required, optional }

typedef LocalHandler = Future<String> Function(String args, DateTime now);

/// A single definition supplies both the palette and the command dispatcher.
class SlashCommand {
  final String name, description, example;
  final Argument argument;
  final LocalHandler? handler;

  const SlashCommand(
    this.name,
    this.description, {
    this.argument = Argument.none,
    this.example = '',
    this.handler,
  });

  String get usage => example.isEmpty ? '/$name' : '/$name $example';
  bool get opensPanel =>
      const {'help', 'gemma', 'voice', 'calendar'}.contains(name);
}

class SlashRequest {
  final SlashCommand spec;
  final String args;
  const SlashRequest(this.spec, this.args);
  String get name => spec.name;

  ActivityCommand? get activity => switch (name) {
    'start' => ActivityCommand(ActivityAction.start, args),
    'log' => ActivityCommand(ActivityAction.instant, args),
    'done' => ActivityCommand(ActivityAction.finish, args),
    'pause' => const ActivityCommand(ActivityAction.pause),
    'resume' => const ActivityCommand(ActivityAction.resume),
    'status' => const ActivityCommand(ActivityAction.elapsed),
    _ => null,
  };

  CalendarRoutine schedule(DateTime now) {
    final draft = CrewLanguage.parse(args, now);
    if (draft == null || (name == 'repeat' && draft.cadence == Cadence.once)) {
      throw FormatException('Try “${spec.usage}”.');
    }
    final date = draft.effective;
    final start = DateTime(date.year, date.month, date.day, 0, draft.minute);
    if (draft.cadence == Cadence.once && !start.isAfter(now)) {
      throw const FormatException('That time has passed. Choose a later time.');
    }
    return draft;
  }
}

class SlashRegistry {
  static final shared = SlashRegistry();
  final _items = <String, SlashCommand>{};
  static const _builtIns = [
    SlashCommand(
      'schedule',
      'Plan a reminder',
      argument: Argument.required,
      example: 'Walk tomorrow at 7 am',
    ),
    SlashCommand(
      'start',
      'Start a timer',
      argument: Argument.required,
      example: 'Reading',
    ),
    SlashCommand(
      'done',
      'Finish the timer or complete a due task by name',
      argument: Argument.optional,
      example: 'Walk',
    ),
    SlashCommand('today', 'See today’s agenda and activity log'),
    SlashCommand(
      'repeat',
      'Plan a recurring reminder',
      argument: Argument.required,
      example: 'Read weekdays at 8 pm for 20 min',
    ),
    SlashCommand(
      'log',
      'Log something you already did',
      argument: Argument.required,
      example: 'Drink water',
    ),
    SlashCommand('pause', 'Pause the current timer'),
    SlashCommand('resume', 'Continue a paused timer'),
    SlashCommand('status', 'Check the timer and elapsed time'),
    SlashCommand('tomorrow', 'See tomorrow’s agenda'),
    SlashCommand('yesterday', 'Review yesterday’s agenda'),
    SlashCommand('calendar', 'Open My Day'),
    SlashCommand('voice', 'Manage chat speech and spoken reminders'),
    SlashCommand('gemma', 'Set up or test local AI'),
    SlashCommand(
      'name',
      'Tell Redscarf what to call you',
      argument: Argument.required,
      example: 'Sam',
    ),
    SlashCommand(
      'greetings',
      'Turn daily hellos on or off',
      argument: Argument.required,
      example: 'on',
    ),
    SlashCommand('help', 'Browse commands and examples'),
  ];

  SlashRegistry() {
    for (final item in _builtIns) {
      _items[item.name] = item;
    }
    register(
      SlashCommand(
        'context',
        'Set a day label',
        argument: Argument.required,
        example: 'Work: WFH weekdays',
        handler: (args, now) async {
          await DayContext.save('Context $args', now);
          return 'Day Context updated. Check My Day.';
        },
      ),
    );
  }

  /// Local extensions can add commands but cannot override other handlers.
  void register(SlashCommand spec) {
    if (!RegExp(r'^[a-z][a-z0-9_-]*$').hasMatch(spec.name) ||
        _items.containsKey(spec.name) ||
        spec.handler == null) {
      throw ArgumentError('Invalid or duplicate command /${spec.name}');
    }
    _items[spec.name] = spec;
  }

  List<SlashCommand> search(String query) {
    final key = query.trim().toLowerCase();
    return [
      for (final item in _items.values)
        if (item.name.startsWith(key)) item,
      for (final item in _items.values)
        if (!item.name.startsWith(key) &&
            ('${item.name} ${item.description} ${item.example}')
                .toLowerCase()
                .contains(key))
          item,
    ];
  }

  SlashRequest? parse(String input) {
    final text = input.trim();
    if (!text.startsWith('/')) return null;
    final token = text.split(RegExp(r'\s+')).first;
    final spec = _items[token.substring(1).toLowerCase()];
    if (spec == null)
      throw const FormatException('Unknown command. Type / to see commands.');
    final args = text
        .substring(token.length)
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
    if ((spec.argument == Argument.required && args.isEmpty) ||
        (spec.argument == Argument.none && args.isNotEmpty) ||
        args.length >
            (const {'schedule', 'repeat'}.contains(spec.name) ? 512 : 240)) {
      throw FormatException('Try “${spec.usage}”.');
    }
    return SlashRequest(spec, args);
  }
}

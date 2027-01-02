import 'activity_log.dart';
import 'crew_language.dart';
import 'day_context.dart';
import 'routine_store.dart';
import 'schedule_book.dart';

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
      ScheduleBook.filters.containsKey(name) ||
      const {'help', 'gemma', 'voice', 'calendar', 'goals'}.contains(name);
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
      'Record an activity or a goal amount',
      argument: Argument.required,
      example: 'Drink water',
    ),
    SlashCommand('goals', 'Browse your goals and review progress'),
    SlashCommand(
      'goal',
      'Create a goal',
      argument: Argument.required,
      example: 'Read 24 books this year',
    ),
    SlashCommand(
      'idea',
      'Keep an idea',
      argument: Argument.required,
      example: 'Interview a chess coach',
    ),
    SlashCommand(
      'note',
      'Save a note',
      argument: Argument.required,
      example: 'Keep the opening short',
    ),
    SlashCommand(
      'ideas',
      'Find your ideas by keyword',
      argument: Argument.optional,
    ),
    SlashCommand(
      'notes',
      'Find your notes by keyword',
      argument: Argument.optional,
    ),
    SlashCommand(
      'progress',
      'See totals and pace',
      argument: Argument.optional,
      example: 'Read',
    ),
    SlashCommand(
      'breakdown',
      'See or set shorter targets',
      argument: Argument.required,
      example: 'Read monthly 2',
    ),
    SlashCommand(
      'review',
      'Compare periods',
      argument: Argument.optional,
      example: 'last week',
    ),
    SlashCommand(
      'rebalance',
      'Preview a catch-up plan',
      argument: Argument.required,
      example: 'Read',
    ),
    SlashCommand(
      'link',
      'Count future timers, logs or routines',
      argument: Argument.required,
      example: 'Fitness to routine Walk',
    ),
    SlashCommand(
      'unlink',
      'Stop automatic credit',
      argument: Argument.required,
      example: 'Fitness',
    ),
    SlashCommand(
      'step',
      'Add a weighted milestone',
      argument: Argument.required,
      example: 'Launch 30 Design',
    ),
    SlashCommand(
      'carry',
      'Carry forward missed amounts',
      argument: Argument.required,
      example: 'Read on',
    ),
    SlashCommand(
      'undo',
      'Undo the latest manual entry for a goal',
      argument: Argument.required,
      example: 'Read',
    ),
    SlashCommand(
      'pause',
      'Pause timer or a named goal',
      argument: Argument.optional,
    ),
    SlashCommand(
      'resume',
      'Resume timer or a named goal',
      argument: Argument.optional,
    ),
    SlashCommand('status', 'Check the timer and elapsed time'),
    SlashCommand('tomorrow', 'See tomorrow’s agenda'),
    SlashCommand('yesterday', 'Review yesterday’s agenda'),
    SlashCommand('calendar', 'Open My Day'),
    SlashCommand('schedules', 'Find and edit saved schedules'),
    SlashCommand('recurring', 'See repeating schedules'),
    SlashCommand('upcoming', 'See the next date of each upcoming schedule'),
    SlashCommand('pending', 'Last unfinished date of each active schedule'),
    SlashCommand('week', 'Open dates this week'),
    SlashCommand('month', 'Open dates this month'),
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
    final content = text.substring(token.length).trim();
    final journal = spec.name == 'idea' || spec.name == 'note';
    final args = journal ? content : content.replaceAll(RegExp(r'\s+'), ' ');
    if ((spec.argument == Argument.required && args.isEmpty) ||
        (spec.argument == Argument.none && args.isNotEmpty) ||
        args.length >
            (journal
                ? 4000
                : const {'schedule', 'repeat'}.contains(spec.name)
                ? 512
                : 240)) {
      throw FormatException('Try “${spec.usage}”.');
    }
    return SlashRequest(spec, args);
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:crows_nest/models/block.dart' as model;
import 'package:crows_nest/models/task.dart';
import 'package:crows_nest/models/execution_session.dart';
import 'package:crows_nest/models/journal_note.dart';
import 'package:crows_nest/models/weather_tag.dart';
import 'package:crows_nest/providers/calendar_provider.dart';
import 'package:crows_nest/providers/theme_provider.dart';
import 'package:crows_nest/services/sound_service.dart';
import 'package:crows_nest/screens/home_screen.dart';
import 'package:crows_nest/widgets/interactive_lookout_deck.dart';

class _Calendar extends ChangeNotifier implements CalendarProvider {
  @override
  DateTime get currentDate => DateTime.now();
  @override
  bool get isDayCharted => false;
  @override
  List<model.Block> get blocks => [];
  @override
  List<Task> get standaloneTasks => [];
  @override
  List<ExecutionSession> get executionSessions => [];
  @override
  List<JournalNote> get journalNotes => [];
  @override
  List<WeatherTag> get weatherTags => [];
  @override
  List<WeatherTag> get todayForecastWeatherTags => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Theme extends ChangeNotifier implements ThemeProvider {
  @override
  String get currentThemeName => 'Ocean';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sound extends ChangeNotifier implements SoundService {
  @override
  bool get soundEnabled => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final size in [const Size(390, 844), const Size(360, 640)]) {
    testWidgets('Expanded banner scrolls to calendar at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<CalendarProvider>(create: (_) => _Calendar()),
          ChangeNotifierProvider<ThemeProvider>(create: (_) => _Theme()),
          ChangeNotifierProvider<SoundService>(create: (_) => _Sound()),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ));
      await tester.pump();
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(scroll.position.pixels, 0);
      final banner = find.byType(InteractiveLookoutDeck);
      expect(banner, findsOneWidget);
      await tester.dragFrom(tester.getCenter(banner), const Offset(0, -400));
      await tester.pump(const Duration(seconds: 1));
      expect(scroll.position.pixels, greaterThan(200));
      scroll.position.jumpTo(0);
      await tester.pump();
      await tester.tap(find.text('View calendar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(scroll.position.pixels, greaterThan(size.height * 0.55));
      // The scene stays expanded and can be reached again by scrolling back.
      scroll.position.jumpTo(0);
      await tester.pump();
      expect(banner, findsOneWidget);
      expect(tester.getSize(banner).height, greaterThan(300));

      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: const String.fromEnvironment('FLAVOR') != 'kids');
  }
}

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'providers/calendar_provider.dart';
import 'providers/theme_provider.dart';
import 'screens/calendar_screen.dart';
import 'screens/crew_chat.dart';
import 'screens/settings_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ChangeNotifierProvider(create: (_) => CalendarProvider(preload: false)),
    ],
    child: const CrowsNestApp(),
  ));
}

final _router = GoRouter(routes: [
  GoRoute(
    path: '/',
    builder: (context, state) => Selector<CalendarProvider, int>(
      selector: (_, calendar) => calendar.restoreGeneration,
      builder: (_, generation, child) => CrewChat(key: ValueKey(generation)),
    ),
  ),
  GoRoute(path: '/calendar', builder: (_, state) => const CalendarScreen()),
  GoRoute(path: '/settings', builder: (_, state) => const SettingsScreen()),
]);

class CrowsNestApp extends StatelessWidget {
  const CrowsNestApp({super.key});

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<ThemeProvider>();
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xff007d70)).copyWith(
      primary: const Color(0xff007669),
      onPrimary: Colors.white,
      surface: const Color(0xfffff9f2),
      onSurface: const Color(0xff102039),
      primaryContainer: const Color(0xffd8f3e6),
      onPrimaryContainer: const Color(0xff0d302c),
      surfaceContainerHigh: const Color(0xfff1ebe3),
    );
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: "Crow's Nest",
      theme: appearance.activeEffectiveThemeMode == AppThemeMode.nordicLight
          ? ThemeData(useMaterial3: true, colorScheme: scheme,
              scaffoldBackgroundColor: scheme.surface,
              appBarTheme: const AppBarTheme(centerTitle: false, scrolledUnderElevation: 0))
          : appearance.themeData,
      routerConfig: _router,
    );
  }
}

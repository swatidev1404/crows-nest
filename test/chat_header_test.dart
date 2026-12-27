import 'package:crows_nest/screens/crew_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Chat header keeps My Day and sound options accessible', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CrewChat()));
    await tester.pump();
    expect(find.text('Redscarf'), findsOneWidget);
    expect(find.byTooltip('My Day'), findsOneWidget);
    expect(find.byType(BottomNavigationBar), findsNothing);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Hear crow call'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });
}

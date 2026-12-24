import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/logbook/logbook_setup_screen.dart';

void main() {
  testWidgets(
      'Keyboard leaves space for the reading and typing keeps the page stable',
      (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    await state.addVehicle(Vehicle(
        payloadKg: 900,
        seatingCapacity: 5,
        id: 'car',
        make: 'Toyota',
        model: 'Corolla'));
    await tester
        .pumpWidget(MaterialApp(home: LogbookSetupScreen(appState: state)));
    final field = find.byType(TextField);
    final start = find.text('Start 12-week logbook');
    expect(find.text('0'), findsOneWidget);
    expect(find.text('km'), findsOneWidget);
    await tester.tap(field);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(start, findsNothing);
    expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(367));
    final original = tester.widget<TextField>(field);
    for (final text in ['4', '42', '42,', '42,1', '42,150']) {
      tester.testTextInput.enterText(text);
      await tester.pump();
      expect(tester.widget<TextField>(field), same(original));
      expect(find.textContaining('Use digits'), findsNothing);
    }
    await tester.pumpAndSettle();
    expect(find.byTooltip('Done').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Done'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(original.focusNode!.hasFocus, isFalse);
    expect(start, findsOneWidget);
    expect(original.controller!.text, '42,150');
  });

  testWidgets(
      'Narrow screen supports large text and rejects malformed readings',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    await state.addVehicle(Vehicle(
        payloadKg: 900,
        seatingCapacity: 5,
        id: 'a',
        make: 'Toyota',
        model: 'Corolla',
        initialOdometer: 12345));
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(
                size: Size(320, 640), textScaler: TextScaler.linear(2)),
            child: LogbookSetupScreen(appState: state))));
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), '1,2');
    await tester.pumpAndSettle();
    expect(find.textContaining('Use digits'), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('Use digits'), findsOneWidget);
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('No vehicle offers setup and hides irrelevant fields',
      (tester) async {
    await tester.pumpWidget(
        MaterialApp(home: LogbookSetupScreen(appState: AppState())));
    expect(find.text('Add vehicle'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}

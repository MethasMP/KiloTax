import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_color.dart';
import 'package:kiloclaim/core/theme/app_theme.dart';
import 'package:kiloclaim/core/theme/app_typography.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/driving_live_ticker.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/audit/forensic_audit_analyzer.dart';
import 'package:kiloclaim/services/engine/evidence_review_service.dart';
import 'package:kiloclaim/services/evidence/passive_trip_ingestion_service.dart';
import 'package:kiloclaim/services/tax/trip_tax_back_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/audit/ato_audit_shield_sheet.dart';
import 'package:kiloclaim/ui/screens/dashboard/task_home_body.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/home_recent_activity.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/home_record_hero.dart';
import 'package:kiloclaim/ui/screens/trips/weekly_swipe_review_screen.dart';
import 'package:kiloclaim/ui/screens/vehicle/vehicle_setup_flow.dart';
import 'package:kiloclaim/ui/widgets/kiloclaim_brand_lockup.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AvailableReceiptFiles extends EvidenceReviewService {
  const _AvailableReceiptFiles();

  @override
  Future<Map<String, ReceiptFileInspection>> inspectReceipts(
    List<VehicleExpense> expenses,
  ) async =>
      {
        for (final expense in expenses)
          expense.id:
              const ReceiptFileInspection(status: ReceiptFileStatus.available),
      };
}

/// Regex matching common emoji Unicode blocks & variation selectors.
final _emojiRegex = RegExp(
  r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}]',
  unicode: true,
);

/// Regex matching forbidden Unicode arrow/chevron text hacks.
final _unicodeArrowRegex = RegExp(r'[→↗›]');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Inter-Bold.ttf')))
        .load();
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
    await (FontLoader('packages/lucide_icons_flutter/Lucide')
          ..addFont(rootBundle
              .load('packages/lucide_icons_flutter/assets/lucide.ttf')))
        .load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<AppState> createPopulatedState({
    TaxMethod taxMethod = TaxMethod.centsPerKm,
    bool withVaguePurposeFlag = false,
  }) async {
    final state = AppState();
    final now = DateTime.now();
    await state.addVehicle(
      Vehicle(
        payloadKg: 900, seatingCapacity: 5, id: 'hilux-1',
        make: 'Toyota',
        model: 'HiLux SR5',
        regoPlate: 'TRD-888',
        initialOdometer: 45000,
        taxMethod: taxMethod,
        logbookStartDate: now.subtract(const Duration(days: 22)),
      ),
    );
    state.recordTrip(
      Trip(
        id: 'trip-bunnings',
        vehicleId: 'hilux-1',
        date: now.subtract(const Duration(hours: 3)),
        startOdometer: 45000,
        endOdometer: 45025,
        distanceKm: 25.0,
        originAddress: 'Depot',
        destinationAddress: 'Bunnings Alexandria',
        purpose: withVaguePurposeFlag
            ? 'work'
            : 'Materials pickup at Bunnings Alexandria for Bondi kitchen reno',
        classification: TripClassification.business,
      ),
    );
    state.recordTrip(
      Trip(
        id: 'trip-personal',
        vehicleId: 'hilux-1',
        date: now.subtract(const Duration(days: 1)),
        startOdometer: 45025,
        endOdometer: 45040,
        distanceKm: 15.0,
        originAddress: 'Home',
        destinationAddress: 'Coogee Beach',
        purpose: 'Personal',
        classification: TripClassification.personal,
      ),
    );
    state.recordExpense(
      VehicleExpense(
        id: 'exp-fuel',
        vehicleId: 'hilux-1',
        date: now.subtract(const Duration(hours: 2)),
        category: ExpenseCategory.fuel,
        amount: 165.0,
        supplier: 'BP Alexandria',
        receiptPath: '/tmp/bp.jpg',
        receiptAudit: ReceiptAuditTrail(
          reviewStatus: ReceiptReviewStatus.confirmed,
          capturedAt: now,
          reviewedAt: now,
        ),
      ),
    );
    return state;
  }

  Future<void> pumpRedesign(
    WidgetTester tester,
    AppState state, {
    List<PassiveTripCandidate> passiveCandidates = const [],
    VoidCallback? onViewTax,
    double width = 390,
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = Size(width, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: TaskHomeBody(
              appState: state,
              evidenceService: const _AvailableReceiptFiles(),
              passiveCandidates: passiveCandidates,
              onViewTax: onViewTax,
            ),
          ),
        ),
      ),
    );
    if (state.isDriving) {
      await tester.pump(const Duration(milliseconds: 300));
    } else {
      await tester.pumpAndSettle();
    }
  }

  testWidgets(
      'Home shows one vehicle and opens the tax summary at double text size',
      (tester) async {
    final state = await createPopulatedState();
    addTearDown(state.dispose);
    var openedTax = false;
    await pumpRedesign(
      tester,
      state,
      width: 320,
      textScale: 2,
      onViewTax: () => openedTax = true,
    );

    final fy = state.activeTaxRule.financialYear;
    final mark = tester.widget<KiloClaimBrandMark>(
      find.byType(KiloClaimBrandMark),
    );
    expect(mark.size, 36);
    expect(find.text(state.primaryVehicle!.displayName), findsOneWidget);
    expect(find.byIcon(LucideIcons.chevronDown), findsNothing);
    expect(find.byKey(const ValueKey('home-vehicle-switcher')), findsNothing);
    expect(find.text('Add another vehicle'), findsNothing);

    // Single FY occurrence in hero subtitle; no standalone method chip on Home header.
    expect(find.textContaining('FY $fy'), findsOneWidget);
    expect(find.text('Cents per km'), findsNothing);
    expect(find.text('ESTIMATED TAX DEDUCTION'), findsOneWidget);

    expect(find.text('Cents per km · FY $fy'), findsOneWidget);
    expect(find.text('Accountant pack'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('home-record-summary-tap')));
    await tester.pumpAndSettle();
    expect(openedTax, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'displays per-trip AUD tax-back via TripTaxBackService in HomeRecentActivity',
    (tester) async {
      final state = await createPopulatedState(taxMethod: TaxMethod.centsPerKm);
      addTearDown(state.dispose);

      await pumpRedesign(tester, state);

      expect(find.byType(HomeRecordHero), findsOneWidget);
      expect(find.byKey(const ValueKey('home-record-summary')), findsOneWidget);
      expect(find.byType(HomeRecentActivity), findsOneWidget);

      final businessTrip =
          state.trips.firstWhere((t) => t.id == 'trip-bunnings');
      final expectedEstimate = TripTaxBackService.estimateTrip(
        trip: businessTrip,
        useLogbookMethod: false,
      );
      final expectedFormatted =
          '+\$${expectedEstimate.estimatedTaxRefundAud.toStringAsFixed(2)}';

      expect(find.text('Bunnings Alexandria'), findsOneWidget);
      expect(find.text(expectedFormatted), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text(r'$0.00'), findsOneWidget);
      expect(find.text('Personal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping Driving record checks pill opens AtoAuditShieldSheet with ForensicAuditReport flags',
    (tester) async {
      final state = await createPopulatedState(
        taxMethod: TaxMethod.logbook,
        withVaguePurposeFlag: true,
      );
      addTearDown(state.dispose);

      // Verify ForensicAuditAnalyzer actually produces a flag for vague purpose.
      final analysis = ForensicAuditAnalyzer().analyze(
        trips: state.trips,
        expenses: state.expenses,
      );
      expect(analysis.redFlags, isNotEmpty);

      await pumpRedesign(tester, state);

      final shieldPill = find.byKey(const ValueKey('home-audit-shield-pill'));
      expect(shieldPill, findsOneWidget);

      // Verify >= 48x48dp touch target on Audit Shield pill.
      final pillSize = tester.getSize(shieldPill);
      expect(pillSize.height, greaterThanOrEqualTo(48.0));
      expect(pillSize.width, greaterThanOrEqualTo(48.0));

      await tester.tap(shieldPill);
      await tester.pumpAndSettle();

      expect(find.byType(AtoAuditShieldSheet), findsOneWidget);
      expect(find.text('Driving record checks'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pending PassiveTripCandidate renders single Action Strip and opens WeeklySwipeReviewScreen',
    (tester) async {
      final state = await createPopulatedState(taxMethod: TaxMethod.logbook);
      addTearDown(state.dispose);

      final passiveCandidate = PassiveTripCandidate(
        id: 'passive-linkt-1',
        source: PassiveIngestionSource.linktToll,
        date: DateTime.now().subtract(const Duration(hours: 5)),
        originLabel: 'Parramatta',
        destinationLabel: 'M4 WestConnex Toll',
        estimatedDistanceKm: 18.5,
        amountAud: 6.45,
        merchantOrClientName: 'Linkt Sydney',
        confidenceScore: 0.78,
        suggestedClassification: TripClassification.business,
        status: PassiveCandidateStatus.pendingReview,
        estimatedTaxBackAud: 5.29,
        rawReferenceId: 'LKT-2026-001',
      );

      await pumpRedesign(
        tester,
        state,
        passiveCandidates: [passiveCandidate],
      );

      final action =
          find.byKey(const ValueKey('home-habit-next-reviewPassive'));
      expect(action, findsOneWidget);
      expect(find.text('Review 1 trip'), findsOneWidget);
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();

      expect(find.byType(WeeklySwipeReviewScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '320px width and 200% text scale render cleanly with zero RenderFlex overflow',
    (tester) async {
      final state = await createPopulatedState(taxMethod: TaxMethod.logbook);
      addTearDown(state.dispose);

      await pumpRedesign(
        tester,
        state,
        width: 320,
        textScale: 2.0,
      );

      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'renders zero emojis and zero Unicode arrow hacks across Home screen',
    (tester) async {
      final state = await createPopulatedState(taxMethod: TaxMethod.logbook);
      addTearDown(state.dispose);

      await pumpRedesign(tester, state);

      final textWidgets = tester.widgetList<Text>(find.byType(Text));
      for (final widget in textWidgets) {
        final content = widget.data ?? widget.textSpan?.toPlainText() ?? '';
        expect(
          _emojiRegex.hasMatch(content),
          isFalse,
          reason: 'Found forbidden emoji in Home text: "$content"',
        );
        expect(
          _unicodeArrowRegex.hasMatch(content),
          isFalse,
          reason: 'Found forbidden Unicode arrow in Home text: "$content"',
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping empty header trigger opens VehicleSetupFlow when no vehicle exists',
    (tester) async {
      final state = AppState();
      addTearDown(state.dispose);

      await pumpRedesign(tester, state);

      final fy = state.activeTaxRule.financialYear;
      expect(find.text('ESTIMATED TAX DEDUCTION'), findsOneWidget);
      expect(find.text('FY $fy'), findsOneWidget);
      expect(find.text('Add your vehicle'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('home-manual-trip-fallback')),
        findsNothing,
      );

      final trigger = find.byKey(const ValueKey('home-vehicle-setup-trigger'));
      expect(trigger, findsOneWidget);
      expect(
        find.descendant(of: trigger, matching: find.text('Set up vehicle')),
        findsOneWidget,
      );

      await tester.tap(trigger);
      await tester.pumpAndSettle();

      expect(find.byType(VehicleSetupFlow), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'welcome hero with vehicle renders logbook setup cleanly at 320px and 2x textScale',
    (tester) async {
      final state = AppState();
      addTearDown(state.dispose);
      await state.addVehicle(
        Vehicle(
          payloadKg: 900, seatingCapacity: 5, id: 'ranger-1',
          make: 'Ford',
          model: 'Ranger',
          regoPlate: 'TRD-001',
          initialOdometer: 1000,
          taxMethod: TaxMethod.logbook,
        ),
      );

      await pumpRedesign(tester, state, width: 320, textScale: 2.0);

      final fy = state.activeTaxRule.financialYear;
      expect(find.byType(HomeRecordHero), findsOneWidget);
      expect(find.text('ESTIMATED TAX DEDUCTION'), findsOneWidget);
      expect(find.text('Checks clear'), findsNothing);
      expect(find.text(r'$0'), findsOneWidget);
      expect(find.text('Logbook · FY $fy'), findsOneWidget);
      expect(find.text('Start your 12-week logbook'), findsOneWidget);
      expect(find.text('Auto-tracking is off'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-habit-next-fixTracking')),
          findsNothing);
      await tester.scrollUntilVisible(
        find.text('Add a past trip'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Add a past trip'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'long vehicle name truncates cleanly without overflow at 320px and 2x textScale',
    (tester) async {
      final state = AppState();
      addTearDown(state.dispose);
      await state.addVehicle(
        Vehicle(
          id: 'long-ute',
          make: 'Mercedes-Benz',
          model: 'Sprinter MWB High Roof Commercial',
          regoPlate: 'TRD-9999',
          initialOdometer: 12000,
          taxMethod: TaxMethod.actualExpenses,
        ),
      );
      state.recordTrip(
        Trip(
          id: 'trip-long-ute',
          vehicleId: 'long-ute',
          date: DateTime.now().subtract(const Duration(hours: 1)),
          startOdometer: 12000,
          endOdometer: 12030,
          distanceKm: 30.0,
          originAddress: 'Depot',
          destinationAddress: 'Job site',
          purpose: 'Deliver scaffolding',
          classification: TripClassification.business,
        ),
      );

      await pumpRedesign(tester, state, width: 320, textScale: 2.0);

      final nameText = tester.widget<Text>(
        find.text(state.primaryVehicle!.displayName),
      );
      expect(nameText.overflow, TextOverflow.ellipsis);
      expect(nameText.maxLines, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Live Driving renders Obsidian Quiet Ledger capsule cleanly at 320px and 2x textScale',
    (tester) async {
      final state = await createPopulatedState(taxMethod: TaxMethod.centsPerKm);
      addTearDown(state.dispose);
      state.startLiveDrive();
      state.updateLiveDriveDistance(12.8);

      await pumpRedesign(tester, state, width: 320, textScale: 2.0);

      final activeDrive = find.byKey(const ValueKey('home-active-drive'));
      expect(find.byType(DrivingLiveTicker), findsOneWidget);
      expect(activeDrive, findsOneWidget);
      expect(find.byType(HomeRecordHero), findsNothing);

      final container = tester.widget<Container>(activeDrive);
      final decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, AppColor.surfaceNavy);

      final distanceText = tester.widget<Text>(find.text('12.8 km'));
      expect(distanceText.style?.fontSize, AppType.metricHero.fontSize);
      expect(distanceText.style?.color, AppColor.onNavy);

      expect(find.text('RECORDING YOUR DRIVE'), findsOneWidget);
      expect(find.text('Finish & review'), findsOneWidget);
      expect(find.text('Open tracking'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      state.endLiveDrive();
    },
  );
}

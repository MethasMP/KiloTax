import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/layout/viewport_budget.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/vehicle.dart';
import '../../../services/scanner/receipt_camera_warmup.dart';
import '../../../state/app_state.dart';
import '../dashboard/evidence_home_screen.dart';
import '../expenses/evidence_expenses_screen.dart';
import '../tax/tax_summary_screen.dart';
import '../evidence/evidence_review_screen.dart';
import '../expenses/receipt_capture_coordinator.dart';
import 'widgets/scaffold_bottom_nav_bar.dart';
import 'widgets/trips_ledger_tab.dart';

class MainScaffoldScreen extends StatefulWidget {
  const MainScaffoldScreen({super.key});

  @override
  State<MainScaffoldScreen> createState() => _MainScaffoldScreenState();
}

class _MainScaffoldScreenState extends State<MainScaffoldScreen> {
  MainDestination _destination = MainDestination.home;
  final Set<int> _visitedTabs = {MainDestination.home.index};
  String? _packVehicleId;
  String? _packYear;
  DateTime? _ledgerDay;
  void _selectLedgerDay(DateTime? day) => setState(() => _ledgerDay = day);
  int _packRequest = 0;
  String _tripsFilter = 'All';
  String? _tripsVehicleId;
  String? _tripsFinancialYear;
  int _tripsRequest = 0;
  String? _lastPrimaryVehicleId;
  String? _lastFinancialYear;
  late final AppLifecycleListener _lifecycle;
  bool _checkingReview = false;
  final GlobalKey _indexedStackKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _checkWeeklyReview);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ReceiptCameraWarmup.preDiscover());
      _checkWeeklyReview();
    });
  }

  Future<void> _checkWeeklyReview() async {
    if (!mounted || _checkingReview) return;
    _checkingReview = true;
    try {
      final appState = context.read<AppState>();
      try {
        await appState.refreshLocationPermission();
      } catch (error) {
        debugPrint('Could not refresh location status: $error');
      }
      if (!mounted) return;
      try {
        await appState.ingestCompletedNativeTrips();
        unawaited(appState.checkRealBluetoothConnection());
      } catch (error) {
        debugPrint('Could not ingest native background trips: $error');
      }
      if (!mounted) return;
      await appState.evaluateWeeklyEvidenceReview();
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('Could not prepare weekly review: $error');
    } finally {
      _checkingReview = false;
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _selectDestination(int index) {
    setState(() {
      _visitedTabs.add(index);
      _destination = MainDestination.values[index];
    });
  }

  void _switchToTripsTab({String filter = 'All'}) {
    final appState = context.read<AppState>();
    setState(() {
      _visitedTabs.add(MainDestination.trips.index);
      _tripsFilter = filter;
      _tripsVehicleId = appState.primaryVehicle?.id;
      _tripsFinancialYear = appState.activeTaxRule.financialYear;
      _tripsRequest++;
      _destination = MainDestination.trips;
    });
  }

  void _openPack() {
    final appState = context.read<AppState>();
    setState(() {
      _visitedTabs.add(MainDestination.tax.index);
      _packVehicleId = appState.primaryVehicle?.id;
      _packYear = appState.activeTaxRule.financialYear;
      _packRequest++;
      _destination = MainDestination.tax;
    });
  }

  void _openReview() {
    final appState = context.read<AppState>();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EvidenceReviewScreen(
          appState: appState,
          vehicleId: appState.primaryVehicle?.id,
          financialYear: appState.activeTaxRule.financialYear,
          onOpenPack: _openPack,
          allPendingRequest: 0,
        ),
      ),
    );
  }

  void _openScanReceipt() {
    final appState = context.read<AppState>();
    ReceiptCaptureCoordinator.openCamera(context, appState);
  }

  Widget _buildTabLayer({
    required int index,
    required int activeIndex,
    required Duration fadeDuration,
    required Widget Function() builder,
  }) {
    if (!_visitedTabs.contains(index)) {
      return const SizedBox.shrink();
    }
    final isActive = index == activeIndex;
    return RepaintBoundary(
      child: IgnorePointer(
        ignoring: !isActive,
        child: AnimatedOpacity(
          opacity: isActive ? 1.0 : 0.0,
          duration: fadeDuration,
          curve: AppMotion.enterCurve,
          child: builder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (primaryVehicleId, taxMethod, financialYear) =
        context.select<AppState, (String?, TaxMethod, String)>(
      (s) => (
        s.primaryVehicle?.id,
        s.primaryVehicle?.taxMethod ?? TaxMethod.centsPerKm,
        s.activeTaxRule.financialYear,
      ),
    );
    if (_lastPrimaryVehicleId != primaryVehicleId ||
        _lastFinancialYear != financialYear) {
      _ledgerDay = null;
      _lastPrimaryVehicleId = primaryVehicleId;
      _lastFinancialYear = financialYear;
      _tripsVehicleId = null;
      _tripsFinancialYear = null;
      _tripsFilter = 'All';
      _tripsRequest++;
    }

    final safeIndex = _destination.index;
    final fadeDuration = AppMotion.respecting(context, AppMotion.state);

    final indexedBody = IndexedStack(
      key: _indexedStackKey,
      index: safeIndex,
      children: [
        _buildTabLayer(
          index: MainDestination.home.index,
          activeIndex: safeIndex,
          fadeDuration: fadeDuration,
          builder: () => EvidenceHomeScreen(
            onViewAll: _switchToTripsTab,
            onReviewTrips: _openReview,
            onViewTax: _openPack,
          ),
        ),
        _buildTabLayer(
          index: MainDestination.trips.index,
          activeIndex: safeIndex,
          fadeDuration: fadeDuration,
          builder: () => TripsLedgerTab(
            key: ValueKey(_tripsRequest),
            selectedDay: _ledgerDay,
            onDayChanged: _selectLedgerDay,
            appState: context.read<AppState>(),
            initialFilter: _tripsFilter,
            initialVehicleId: _tripsVehicleId,
            financialYear: _tripsFinancialYear,
          ),
        ),
        _buildTabLayer(
          index: MainDestination.expenses.index,
          activeIndex: safeIndex,
          fadeDuration: fadeDuration,
          builder: () => EvidenceExpensesScreen(
            onOpenPack: _openPack,
            selectedDay: _ledgerDay,
            onDayChanged: _selectLedgerDay,
          ),
        ),
        _buildTabLayer(
          index: MainDestination.tax.index,
          activeIndex: safeIndex,
          fadeDuration: fadeDuration,
          builder: () => TaxSummaryScreen(
            onViewTrips: _switchToTripsTab,
            initialVehicleId: _packVehicleId,
            initialFinancialYear: _packYear,
            scopeRequest: _packRequest,
          ),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final budget = ViewportBudget.fromConstraints(context, constraints);
        final useNavigationRail = budget.widthClass == WidthClass.expanded;

        if (!useNavigationRail) {
          return Scaffold(
            extendBody: false,
            body: indexedBody,
            bottomNavigationBar: ScaffoldBottomNavBar(
              currentIndex: safeIndex,
              taxMethod: taxMethod,
              onTabSelected: _selectDestination,
              onCenterActionTap: _openScanReceipt,
            ),
          );
        }

        return Scaffold(
          backgroundColor: AppColor.canvas,
          extendBody: false,
          body: Row(
            children: [
              ColoredBox(
                color: AppColor.surface,
                child: SafeArea(
                  right: false,
                  child: _buildNavigationRail(
                    selectedIndex: safeIndex,
                    onDestinationSelected: (index) {
                      AppHaptic.select();
                      _selectDestination(index);
                    },
                    onCaptureTap: _openScanReceipt,
                  ),
                ),
              ),
              const VerticalDivider(
                width: 1,
                thickness: 1,
                color: AppColor.hairline,
              ),
              Expanded(
                child: ColoredBox(
                  color: AppColor.canvas,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: indexedBody,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNavigationRail({
    required int selectedIndex,
    required ValueChanged<int> onDestinationSelected,
    required VoidCallback onCaptureTap,
  }) {
    return LayoutBuilder(
      builder: (context, railConstraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: railConstraints.maxHeight),
            child: IntrinsicHeight(
              child: NavigationRail(
                backgroundColor: AppColor.surface,
                selectedIndex: selectedIndex,
                onDestinationSelected: onDestinationSelected,
                labelType: NavigationRailLabelType.all,
                useIndicator: false,
                selectedIconTheme: const IconThemeData(
                  color: AppColor.brand,
                  size: 22,
                ),
                unselectedIconTheme: const IconThemeData(
                  color: AppColor.inkMuted,
                  size: 22,
                ),
                selectedLabelTextStyle:
                    AppType.navLabel.copyWith(color: AppColor.brand),
                unselectedLabelTextStyle:
                    AppType.navLabel.copyWith(color: AppColor.inkMuted),
                leading: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  child: ScanReceiptNavButton(
                    onTap: onCaptureTap,
                    dimension: 52,
                    radius: 18,
                    iconSize: AppIconSize.navigation,
                    haloWidth: 0,
                  ),
                ),
                destinations: [
                  for (final destination in MainDestination.values)
                    NavigationRailDestination(
                      icon: Icon(destination.icon),
                      label: Text(
                        destination.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

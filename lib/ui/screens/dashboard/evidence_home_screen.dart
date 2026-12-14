import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_color.dart';
import '../../../data/models/vehicle.dart';
import '../../../state/app_state.dart';
import '../cpk/cpk_home_body.dart';
import '../logbook/logbook_home_body.dart';

/// Screen 5 & 6 Polymorphic Router:
/// Routes to dedicated [CpkHomeBody] or [LogbookHomeBody] based on vehicle tax strategy.
/// Zero cross-contamination, 100% clean domain boundary.
class EvidenceHomeScreen extends StatelessWidget {
  final VoidCallback? onViewAll;
  final VoidCallback? onReviewTrips;
  final VoidCallback? onViewTax;

  const EvidenceHomeScreen(
      {super.key, this.onViewAll, this.onReviewTrips, this.onViewTax});

  @override
  Widget build(BuildContext context) {
    final isLogbook = context.select<AppState, bool>(
      (s) => s.primaryVehicle?.taxMethod == TaxMethod.logbook,
    );
    final appState = context.read<AppState>();

    return Scaffold(
      backgroundColor: AppColor.canvas,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: isLogbook
                ? LogbookHomeBody(
                    appState: appState,
                    onViewAll: onViewAll,
                    onReviewTrips: onReviewTrips,
                    onViewTax: onViewTax)
                : CpkHomeBody(
                    appState: appState,
                    onViewAll: onViewAll,
                    onReviewTrips: onReviewTrips,
                    onViewTax: onViewTax),
          ),
        ),
      ),
    );
  }
}

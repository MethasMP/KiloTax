import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/vehicle.dart';

/// Primary destinations shared between [ScaffoldBottomNavBar] and the
/// expanded-width [NavigationRail] in `MainScaffoldScreen`.
enum MainDestination {
  home('Home', AppIcons.home),
  trips('Trips', AppIcons.trips),
  expenses('Expenses', Icons.receipt_long_outlined),
  tax('Tax', AppIcons.tax);

  final String label;
  final IconData icon;
  const MainDestination(this.label, this.icon);
}

/// Shared primary scan-receipt action button used in both the compact bottom
/// navigation bar and the expanded navigation rail.
class ScanReceiptNavButton extends StatelessWidget {
  final VoidCallback onTap;
  final double dimension;
  final double radius;
  final double iconSize;

  const ScanReceiptNavButton({
    super.key,
    required this.onTap,
    this.dimension = 60,
    this.radius = 20,
    this.iconSize = AppIconSize.feature,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.all(Radius.circular(radius));

    void handleTap() {
      HapticFeedback.mediumImpact();
      onTap();
    }

    return Semantics(
      label: 'Scan receipt',
      onTap: handleTap,
      button: true,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: dimension,
        child: Material(
          color: AppColor.brand,
          elevation: 3,
          borderRadius: borderRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: handleTap,
            borderRadius: borderRadius,
            child: Icon(
              AppIcons.scan,
              color: AppColor.onNavy,
              size: iconSize,
            ),
          ),
        ),
      ),
    );
  }
}

class ScaffoldBottomNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onCenterActionTap;
  final TaxMethod taxMethod;
  const ScaffoldBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
    required this.onCenterActionTap,
    this.taxMethod = TaxMethod.centsPerKm,
  });

  static const double barContentHeight = 72;
  static const double barBottomGap = 0;
  static double clearanceFor(BuildContext context, {TaxMethod? taxMethod}) =>
      16;

  @override
  Widget build(BuildContext context) {
    const destinations = MainDestination.values;

    return Material(
      color: AppColor.surface,
      child: SafeArea(
        top: false,
        child: Container(
          constraints: BoxConstraints(
              minHeight:
                  taxMethod == TaxMethod.logbook ? 56 : barContentHeight),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          decoration: const BoxDecoration(
            color: AppColor.surface,
            border: Border(top: BorderSide(color: AppColor.hairline)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: _destination(context, destinations[0], 0)),
              Expanded(child: _destination(context, destinations[1], 1)),
              if (taxMethod != TaxMethod.logbook)
                Expanded(child: _captureAction()),
              Expanded(child: _destination(context, destinations[2], 2)),
              Expanded(child: _destination(context, destinations[3], 3)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _destination(
      BuildContext context, MainDestination destination, int index) {
    final selected = currentIndex == index;
    return Semantics(
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          onTabSelected(index);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 48,
                height: 32,
                child: Icon(destination.icon,
                    size: 22,
                    color: selected ? AppColor.brand : AppColor.inkMuted),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  destination.label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppType.navLabel.copyWith(
                      height: 1.3,
                      color: selected ? AppColor.brand : AppColor.inkMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _captureAction() {
    return Center(
      heightFactor: 1,
      child: ScanReceiptNavButton(onTap: onCenterActionTap),
    );
  }
}

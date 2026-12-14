import 'package:flutter/material.dart';

import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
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
    this.dimension = 48,
    this.radius = 24,
    this.iconSize = AppIconSize.control,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.all(Radius.circular(radius));

    void handleTap() {
      AppHaptic.commit();
      onTap();
    }

    return Semantics(
      label: 'Scan receipt',
      onTap: handleTap,
      button: true,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: dimension,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColor.brand,
            borderRadius: borderRadius,
            boxShadow: AppElevation.accentGlow(AppColor.brand),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: borderRadius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: handleTap,
              borderRadius: borderRadius,
              child: Center(
                child: Icon(
                  AppIcons.scan,
                  color: AppColor.onNavy,
                  size: iconSize,
                ),
              ),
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

  static const double barContentHeight = 64;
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
          constraints: const BoxConstraints(
            minHeight: barContentHeight,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: S.sm,
            vertical: S.xs,
          ),
          decoration: const BoxDecoration(
            color: AppColor.surface,
            border: Border(top: BorderSide(color: AppColor.hairline)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: _destination(context, destinations[0], 0)),
              Expanded(child: _destination(context, destinations[1], 1)),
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
    final foreground = selected ? AppColor.brand : AppColor.inkMuted;
    final duration = AppMotion.respecting(context, AppMotion.state);

    return Semantics(
      selected: selected,
      child: InkWell(
        borderRadius: R.cardR,
        onTap: () {
          AppHaptic.select();
          onTabSelected(index);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.xxs, vertical: S.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 48,
                height: 30,
                child: Center(
                  child: AnimatedContainer(
                    duration: duration,
                    curve: AppMotion.pressIn,
                    width: selected ? 48 : 32,
                    height: 30,
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColor.brandTint
                          : Colors.transparent,
                      borderRadius: R.chipR,
                    ),
                    child: Center(
                      child: Icon(
                        destination.icon,
                        size: 22,
                        color: foreground,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: S.xxs),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedDefaultTextStyle(
                  duration: duration,
                  curve: AppMotion.pressIn,
                  style: AppType.navLabel.copyWith(
                    color: foreground,
                    fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
                  ),
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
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

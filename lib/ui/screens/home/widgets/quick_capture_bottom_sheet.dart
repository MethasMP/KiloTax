import '../../../../core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../state/app_state.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../cpk/cpk_trip_entry_screen.dart';
import '../../logbook/logbook_trip_entry_screen.dart';
import '../../trips/trip_live_tracking_screen.dart';

class QuickCaptureBottomSheet {
  static void showTripCaptureModeSheet(
      BuildContext context, AppState appState) {
    HapticFeedback.mediumImpact();
    final isLogbook = appState.primaryVehicle?.taxMethod == TaxMethod.logbook;

    AppBottomSheet.show(
      context,
      builder: (ctx) => AppBottomSheet(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Record Work Trip',
                style: AppType.section,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                'Choose how you want to record this trip:',
                style: AppType.secondary.copyWith(fontWeight: FontWeight.w500),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),

              QuickCaptureOptionTile(
                icon: LucideIcons.navigation,
                color: AppColor.positive,
                title: 'Record with GPS',
                subtitle: 'Start and stop a drive. Location access is needed.',
                onTap: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          TripLiveTrackingScreen(appState: appState),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),

              QuickCaptureOptionTile(
                icon: AppIcons.edit,
                color: AppColor.surfaceNavy,
                title: 'Add a past trip',
                subtitle: isLogbook
                    ? 'Enter exact distance, purpose, and odometer readings'
                    : 'Enter the date, distance and work purpose. No location access needed.',
                onTap: () {
                  Navigator.of(ctx).pop();
                  if (isLogbook) {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            LogbookTripEntryScreen(appState: appState),
                      ),
                    );
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => CpkTripEntryScreen(appState: appState),
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text('Back',
                    style: AppType.secondary
                        .copyWith(fontWeight: FontWeight.w500)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class QuickCaptureOptionTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const QuickCaptureOptionTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(color: AppColor.line),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: AppIconSize.control),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppType.cardTitle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: AppType.secondary,
                    ),
                  ],
                ),
              ),
              const Icon(AppIcons.next,
                  size: AppIconSize.inline, color: AppColor.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

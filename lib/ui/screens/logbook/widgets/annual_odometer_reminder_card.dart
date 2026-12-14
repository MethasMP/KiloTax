import '../../../../core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/annual_odometer.dart';
import '../../../../services/tax/ato_tax_period_engine.dart';
import '../../../../state/app_state.dart';
import 'odometer_camera_capture_sheet.dart';

/// ATO Statutory 30 June Closing Odometer Alert Widget (ITAA 1997 s 28-125).
///
/// Reminds tradies & sole traders in Years 1–5 of their 5-year logbook exemption
/// to record their closing 30 June odometer reading to protect their tax deduction.
class AnnualOdometerReminderCard extends StatelessWidget {
  final AppState appState;

  const AnnualOdometerReminderCard({super.key, required this.appState});

  void _showRecordOdometerDialog(BuildContext context) {
    final vehicle = appState.primaryVehicle;
    if (vehicle == null) return;

    final now = DateTime.now();
    final periodEngine = const AtoTaxPeriodEngine();
    final targetFy = now.month == 7
        ? AtoFinancialYear(now.year - 1)
        : periodEngine.forDate(now);
    final fyLabel = targetFy.shortLabel;

    final textController = TextEditingController(
      text: appState.currentOdometer.toStringAsFixed(0),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColor.attentionTint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                AppIcons.odometer,
                color: AppColor.attentionStrong,
                size: AppIconSize.control,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Record EOFY Odometer',
                style: AppType.section.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColor.ink,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the closing odometer for $fyLabel (as at 30 June) for ${vehicle.regoPlate.isNotEmpty ? vehicle.regoPlate : vehicle.model}:',
              style: AppType.secondary.copyWith(height: 1.4),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: textController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              autofocus: true,
              style: AppType.cardNumeric,
              decoration: InputDecoration(
                labelText: 'Closing Odometer (km)',
                hintText: '0',
                hintStyle: AppType.numericHint(AppType.cardNumeric),
                suffixText: 'km',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                OdometerCameraCaptureSheet.show(
                  context,
                  appState: appState,
                  isStart: false,
                );
              },
              icon: const Icon(AppIcons.camera, size: AppIconSize.inline),
              label: const Text('Capture Cluster Photo'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColor.brand,
                side: const BorderSide(color: AppColor.line),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel',
                style: TextStyle(color: AppColor.inkSubtle)),
          ),
          FilledButton(
            onPressed: () {
              final val = double.tryParse(textController.text.trim());
              if (val != null && val >= 0) {
                HapticFeedback.heavyImpact();
                final existing =
                    appState.getAnnualOdometer(vehicle.id, fyLabel);
                final record = (existing ??
                        AnnualVehicleOdometer(
                          id: 'annual_${vehicle.id}_$fyLabel',
                          vehicleId: vehicle.id,
                          financialYear: fyLabel,
                          openingDate: DateTime(targetFy.startYear, 7, 1),
                          openingOdometer: vehicle.initialOdometer,
                        ))
                    .copyWith(
                  closingDate: DateTime(targetFy.endYear, 6, 30),
                  closingOdometer: val,
                );
                appState.recordAnnualOdometer(record);
                Navigator.of(ctx).pop();
                AppToast.show(
                  context,
                  'EOFY odometer (${val.toStringAsFixed(0)} km) saved',
                  isError: false,
                );
              }
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.positive,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Save Record',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!appState.isAnnualOdometerRequired()) {
      return const SizedBox.shrink();
    }

    final now = DateTime.now();
    final periodEngine = const AtoTaxPeriodEngine();
    final targetFy = now.month == 7
        ? AtoFinancialYear(now.year - 1)
        : periodEngine.forDate(now);
    final fyLabel = targetFy.shortLabel;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColor.attentionTintSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColor.attentionTintStrong,
          width: 1.2,
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColor.scrimSoft,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColor.attentionTint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColor.attentionStrong.withValues(alpha: 0.3),
                    width: 1,
                  ),
                ),
                child: const Icon(
                  LucideIcons.shieldAlert,
                  color: AppColor.attentionStrong,
                  size: AppIconSize.control,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'EOFY Odometer Required',
                          style: AppType.bodyStrong.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColor.attentionInk,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColor.attentionTintStrong,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            's 28-125',
                            style: AppType.navLabel.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColor.attentionInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Record your June 30 closing odometer to protect your 5-year logbook exemption for $fyLabel.',
                      style: AppType.navLabel.copyWith(
                        fontWeight: FontWeight.w400,
                        height: 1.35,
                        color: AppColor.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _showRecordOdometerDialog(context),
                  icon: const Icon(AppIcons.odometer, size: AppIconSize.inline),
                  label: Text(
                    'Record 30 June Odometer',
                    style: AppType.secondary.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColor.brand,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Capture Photo',
                onPressed: () {
                  HapticFeedback.lightImpact();
                  OdometerCameraCaptureSheet.show(
                    context,
                    appState: appState,
                    isStart: false,
                  );
                },
                icon: const Icon(AppIcons.camera, size: AppIconSize.control),
                style: IconButton.styleFrom(
                  backgroundColor: AppColor.surface,
                  foregroundColor: AppColor.brand,
                  side: const BorderSide(color: AppColor.line),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

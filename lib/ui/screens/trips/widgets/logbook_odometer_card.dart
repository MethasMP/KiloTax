import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_space.dart';
import '../../logbook/widgets/logbook_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../state/app_state.dart';

class LogbookOdometerCard extends StatelessWidget {
  final AppState appState;
  final double startOdometer;
  final double endOdometer;
  final ValueChanged<double> onEndOdometerChanged;
  final ValueChanged<double> onStartOdometerChanged;

  const LogbookOdometerCard({
    super.key,
    required this.appState,
    required this.startOdometer,
    required this.endOdometer,
    required this.onEndOdometerChanged,
    required this.onStartOdometerChanged,
  });

  void _showEditOdoDialog(BuildContext context, {bool end = false}) {
    HapticFeedback.mediumImpact();
    final reading = end ? endOdometer : startOdometer;
    final controller = TextEditingController(
      text: reading > 0 ? reading.toStringAsFixed(1) : '',
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(AppIcons.odometer,
                color: AppColor.surfaceNavy, size: AppIconSize.control),
            SizedBox(width: 8),
            Expanded(
                child: Text(
                    end ? 'Adjust end odometer' : 'Adjust Start Odometer',
                    style: AppType.cardTitle
                        .copyWith(fontWeight: FontWeight.w700))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              end
                  ? 'Enter the dashboard reading at the end of the journey.'
                  : 'Enter the dashboard reading at the start of the journey.',
              style: AppType.secondary,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              style: AppType.section.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: AppType.tabular,
                color: AppColor.ink,
              ),
              decoration: InputDecoration(
                suffixText: 'km',
                hintText: '0',
                hintStyle: AppType.numericHint(
                  AppType.section.copyWith(fontWeight: FontWeight.w700),
                ),
                filled: true,
                fillColor: AppColor.canvas,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel',
                style: TextStyle(color: AppColor.inkMuted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.surfaceNavy,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              final val =
                  double.tryParse(controller.text.replaceAll(',', '').trim());
              if (val != null &&
                  val.isFinite &&
                  (end ? val > startOdometer : val >= 0)) {
                (end ? onEndOdometerChanged : onStartOdometerChanged)(val);
                Navigator.of(ctx).pop();
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LogbookPanel(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Odometer', style: AppType.section),
        TextButton.icon(
            onPressed: () => _showEditOdoDialog(context),
            style: TextButton.styleFrom(
                foregroundColor: AppColor.ink, minimumSize: const Size(48, 48)),
            icon: const Icon(AppIcons.edit, size: AppIconSize.inline),
            label: const Text('Edit start')),
      ]),
      const SizedBox(height: S.md),
      _reading('Start', startOdometer),
      const Divider(height: S.xxl, color: AppColor.hairline),
      _reading('End', endOdometer),
      TextButton(
          onPressed: () => _showEditOdoDialog(context, end: true),
          child: const Text('Edit end')),
      const SizedBox(height: S.lg),
      const Text(
          'Check both readings against your dashboard. The suggested end uses the start reading plus distance.',
          style: AppType.secondary),
    ]));
  }

  Widget _reading(String label, double value) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: AppType.secondary),
        const SizedBox(height: S.xs),
        Text('${value.toStringAsFixed(1)} km', style: AppType.cardNumeric),
      ]);
}

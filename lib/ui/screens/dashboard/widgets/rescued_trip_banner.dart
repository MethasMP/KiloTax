import '../../../../data/models/vehicle.dart';
import '../../../../services/vehicle/vehicle_classification_engine.dart';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/in_flight_trip.dart';
import '../../../../services/tracking/geocoding_service.dart';
import '../../../../state/app_state.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';

/// Banner widget displayed at the top of Dashboard when an in-flight trip
/// has been resurrected after an unexpected iOS app kill or crash.
/// Built with ultra-lazy 1-tap ergonomics for tradies sitting in their ute.
class RescuedTripBanner extends StatefulWidget {
  final AppState appState;
  final InFlightTrip orphanedTrip;

  const RescuedTripBanner({
    super.key,
    required this.appState,
    required this.orphanedTrip,
  });

  @override
  State<RescuedTripBanner> createState() => _RescuedTripBannerState();
}

class _RescuedTripBannerState extends State<RescuedTripBanner> {
  bool _isResolvingAddresses = true;
  String _startAddress = 'Starting Point';
  String _endAddress = 'Interrupted Location';
  bool _isClaiming = false;

  @override
  void initState() {
    super.initState();
    _resolveAddresses();
  }

  Future<void> _resolveAddresses() async {
    final trip = widget.orphanedTrip;
    String start = trip.originAddress ?? 'Trip Origin';
    String end = trip.lastAddress ?? 'Interrupted Site';

    try {
      if (trip.originAddress == null && trip.startLatitude != 0.0) {
        start = await GeocodingService.reverseGeocode(
          trip.startLatitude,
          trip.startLongitude,
        );
      }
      if (trip.lastAddress == null && trip.lastLatitude != 0.0) {
        end = await GeocodingService.reverseGeocode(
          trip.lastLatitude,
          trip.lastLongitude,
        );
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _startAddress = start;
        _endAddress = end;
        _isResolvingAddresses = false;
      });
    }
  }

  Future<void> _claimTrip() async {
    HapticFeedback.heavyImpact();
    setState(() => _isClaiming = true);

    await widget.appState.rescueOrphanedTrip(
      saveToLogbook: true,
      resolvedOrigin: _startAddress,
      resolvedDestination: _endAddress,
    );

    if (mounted && widget.appState.orphanedInFlightTrip != null) {
      setState(() => _isClaiming = false);
      AppToast.show(
          context, 'Trip not saved. Your recording is still available.',
          isError: true);
      return;
    }
    if (mounted) {
      AppToast.show(
        context,
        'Trip saved (+${widget.orphanedTrip.distanceKm.toStringAsFixed(1)} km)',
        isError: false,
      );
    }
  }

  Future<void> _confirmAndDiscardTrip() async {
    HapticFeedback.lightImpact();
    final bool? confirm = await showAdaptiveDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => AlertDialog.adaptive(
        title: const Text(
          'Discard Rescued Drive?',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'This will permanently discard this ${widget.orphanedTrip.distanceKm.toStringAsFixed(1)} km drive. You will not be able to claim this tax deduction data for your ATO logbook.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Keep Trip'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: AppColor.critical,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(
              'Discard',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      HapticFeedback.mediumImpact();
      await widget.appState.discardOrphanedTrip();
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.orphanedTrip;
    final rate = widget.appState.activeTaxRule.centsPerKmRate;
    final vehicle = widget.appState.vehicles
        .where((v) => v.id == trip.vehicleId)
        .firstOrNull;
    final canShowCpk =
        VehicleClassificationEngine.canIllustrateCarMethods(vehicle) &&
            vehicle?.taxMethod == TaxMethod.centsPerKm;
    final taxDeductionAud = canShowCpk ? trip.distanceKm * rate : 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColor.attentionTintSoft, // Warm amber background
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColor.attentionTintStrong, // Amber highlight border
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColor.attentionStrong.withValues(alpha: 0.12),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColor.attentionStrong,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          const Icon(LucideIcons.shieldCheck,
                              size: 13, color: Colors.white),
                          const SizedBox(width: 5),
                          Text(
                            'RESCUED IN-FLIGHT DRIVE',
                            style: AppType.eyebrow.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${trip.distanceKm.toStringAsFixed(1)} km',
                      style: AppType.secondary.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColor.surfaceNavy,
                      ),
                    ),
                  ],
                ),
                Semantics(
                  button: true,
                  label: 'Dismiss rescued trip banner',
                  child: IconButton(
                    onPressed: _confirmAndDiscardTrip,
                    icon: const Icon(LucideIcons.x,
                        size: 18, color: AppColor.inkMuted),
                    padding: const EdgeInsets.all(12),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    splashRadius: 24,
                    tooltip: 'Discard',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Your previous drive was interrupted when the app closed. KiloClaim protected your tax deduction data.',
              style: AppType.navLabel.copyWith(
                color: AppColor.attentionInk,
                height: 1.35,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColor.attentionTint),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(LucideIcons.mapPin,
                                size: 12, color: AppColor.inkMuted),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                _isResolvingAddresses
                                    ? 'Resolving route...'
                                    : '$_startAddress → $_endAddress',
                                style: AppType.navLabel.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: AppColor.surfaceNavy,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColor.positive.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      canShowCpk
                          ? '+\$${taxDeductionAud.toStringAsFixed(2)} Tax Claim'
                          : 'Trip record',
                      style: AppType.navLabel.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColor.positive,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Save rescued trip to ATO Logbook',
                    child: FilledButton(
                      onPressed: _isClaiming ? null : _claimTrip,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColor.surfaceNavy,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                      ),
                      child: _isClaiming
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(LucideIcons.fileCheck, size: 16),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Save to ATO Logbook',
                                    style: AppType.secondary.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: 'Discard rescued trip',
                  child: OutlinedButton(
                    onPressed: _isClaiming ? null : _confirmAndDiscardTrip,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColor.attentionInk,
                      side:
                          const BorderSide(color: AppColor.attentionTintStrong),
                      minimumSize: const Size(64, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                    ),
                    child: Text(
                      'Discard',
                      style: AppType.secondary.copyWith(
                        color: AppColor.attentionInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

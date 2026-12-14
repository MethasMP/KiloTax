import '../../../../core/theme/app_icons.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../../widgets/layout/keyboard_inset_padding.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/audit_evidence.dart';
import '../../../../services/ocr/odometer_ocr_service.dart';
import '../../../../state/app_state.dart';
import '../../../widgets/app_bottom_sheet.dart';

/// Apple HIG-inspired in-app camera capture sheet for statutory odometer photos.
/// Ensures real-time capture from camera hardware only (no gallery upload fraud),
/// attaches tamper-evident timestamps, and computes SHA-256 hashes to prevent reuse.
class OdometerCameraCaptureSheet extends StatefulWidget {
  final AppState appState;
  final bool isStart;
  final ImagePicker? imagePicker;

  const OdometerCameraCaptureSheet({
    super.key,
    required this.appState,
    required this.isStart,
    this.imagePicker,
  });

  static Future<void> show(
    BuildContext context, {
    required AppState appState,
    required bool isStart,
  }) {
    return AppBottomSheet.show(
      context,
      builder: (_) => OdometerCameraCaptureSheet(
        appState: appState,
        isStart: isStart,
      ),
    );
  }

  @override
  State<OdometerCameraCaptureSheet> createState() =>
      _OdometerCameraCaptureSheetState();
}

class _OdometerCameraCaptureSheetState
    extends State<OdometerCameraCaptureSheet> {
  late final ImagePicker _picker;
  File? _capturedFile;
  String? _imageHash;
  DateTime? _capturedAt;
  double? _detectedOdometerKm;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _picker = widget.imagePicker ?? ImagePicker();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openCamera();
    });
  }

  Future<void> _openCamera() async {
    HapticFeedback.mediumImpact();
    try {
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
        maxWidth: 1600,
        preferredCameraDevice: CameraDevice.rear,
      );

      if (photo != null) {
        final rawFile = File(photo.path);
        final (evidence, error) =
            await widget.appState.evidenceVaultService.registerEvidence(
          rawFile: rawFile,
          evidenceType: widget.isStart
              ? EvidenceType.odometerStart
              : EvidenceType.odometerEnd,
          vehicleId: widget.appState.primaryVehicle?.id,
          existingEvidence: widget.appState.evidenceList,
          watermarkMetadata: {
            'regoPlate': widget.appState.primaryVehicle?.regoPlate ?? '',
            'timestamp': DateTime.now().toIso8601String(),
          },
        );

        if (error != null) {
          if (mounted) {
            AppToast.show(context, error, isError: true);
            if (_capturedFile == null) {
              Navigator.of(context).pop();
            }
          }
          return;
        }

        if (evidence != null) {
          final file = File(evidence.storagePath);
          setState(() {
            _capturedFile = file;
            _imageHash = evidence.imageSha256;
            _capturedAt = evidence.capturedAt;
            _detectedOdometerKm = null;
          });
          final ocrResult = await OdometerOcrService.extractFromImage(
            file,
            lastKnownOdometerKm: widget.appState.currentOdometer,
          );
          if (mounted && ocrResult.hasReading) {
            setState(() {
              _detectedOdometerKm = ocrResult.readingKm;
            });
          }
        }
      } else if (_capturedFile == null && mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(context, 'Camera unavailable', isError: true);
        Navigator.of(context).pop();
      }
    }
  }

  Future<void> _savePhoto() async {
    if (_capturedFile == null || _imageHash == null || _capturedAt == null) {
      return;
    }
    setState(() => _isSaving = true);
    HapticFeedback.heavyImpact();

    final (success, error) =
        await widget.appState.saveOdometerPhotoWithIntegrity(
      isStart: widget.isStart,
      photoPath: _capturedFile!.path,
      imageHash: _imageHash!,
      captureDate: _capturedAt!,
    );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (success) {
      Navigator.of(context).pop();
      AppToast.show(
        context,
        '${widget.isStart ? "Start" : "Finish"} odometer photo saved',
        isError: false,
      );
    } else {
      AppToast.show(context, error ?? 'Failed to save photo', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vehicle = widget.appState.primaryVehicle;
    final captureTitle =
        widget.isStart ? 'Day 1 Starting Odometer' : 'Day 84 Final Odometer';

    return Container(
      decoration: const BoxDecoration(
        color: AppColor.surfaceNavy,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: KeyboardInsetPadding(
        basePadding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      captureTitle,
                      style: AppType.cardTitle.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${vehicle?.displayName ?? "Primary Vehicle"} • Odometer Proof',
                      style: AppType.navLabel.copyWith(
                        color: Colors.white60,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                Semantics(
                  button: true,
                  label: 'Close odometer capture',
                  child: IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: const Icon(AppIcons.close,
                        color: Colors.white70, size: AppIconSize.control),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            LayoutBuilder(
              builder: (context, constraints) {
                final previewHeight = constraints.maxWidth.isFinite
                    ? (constraints.maxWidth * 0.58).clamp(150.0, 240.0)
                    : 220.0;
                return Container(
                  height: previewHeight,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_capturedFile != null)
                        Image.file(
                          _capturedFile!,
                          cacheWidth: 960,
                          fit: BoxFit.cover,
                        )
                      else
                        const Center(
                          child: CircularProgressIndicator(
                              color: AppColor.positive),
                        ),

                      Positioned(
                        top: 12,
                        left: 12,
                        right: 12,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(LucideIcons.shieldCheck,
                                      color: AppColor.positive,
                                      size: AppIconSize.inline),
                                  const SizedBox(width: 4),
                                  Text(
                                    vehicle?.regoPlate ?? 'AUDIT',
                                    style: AppType.navLabel.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Text(
                                Formatters.date(_capturedAt ?? DateTime.now()),
                                style: AppType.navLabel.copyWith(
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      Positioned(
                        bottom: 12,
                        left: 12,
                        right: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Live Camera Capture',
                                style: AppType.navLabel.copyWith(
                                  color: Colors.white70,
                                ),
                              ),
                              if (_imageHash != null)
                                Text(
                                  'SHA-256: ${_imageHash!.substring(0, 8)}...',
                                  style: AppType.navLabel.copyWith(
                                    color: AppColor.positive,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            if (_detectedOdometerKm != null) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColor.positive.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColor.positive.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.scanLine,
                      color: AppColor.positive,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Odometer detected: ${Formatters.odometer(_detectedOdometerKm!)}',
                        style: AppType.secondary.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),

            Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Retake odometer photo',
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isSaving ? null : _openCamera,
                      child: Text(
                        'Retake',
                        style: AppType.bodyStrong.copyWith(color: Colors.white),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: Semantics(
                    button: true,
                    label: 'Save odometer photo',
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColor.positive,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: (_capturedFile == null || _isSaving)
                          ? null
                          : _savePhoto,
                      child: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'Save Photo',
                              style: AppType.cardTitle.copyWith(
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }
}

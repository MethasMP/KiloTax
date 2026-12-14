import 'dart:io';
import 'package:flutter/material.dart';
import '../../../widgets/layout/keyboard_inset_padding.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/tactile_primary_button.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/audit_evidence.dart';
import '../../../../state/app_state.dart';

/// Trade Gear Registration Sheet (ATO s 8-1 Travel Substantiation)
/// Captures in-vehicle trade tool photo & tool description into the unified audit vault.
class TradeGearRegistrationSheet extends StatefulWidget {
  final AppState appState;
  final ImagePicker? imagePicker;

  const TradeGearRegistrationSheet({
    super.key,
    required this.appState,
    this.imagePicker,
  });

  static Future<bool?> show(
    BuildContext context, {
    required AppState appState,
    ImagePicker? imagePicker,
  }) {
    return AppBottomSheet.show<bool>(
      context,
      builder: (_) => TradeGearRegistrationSheet(
        appState: appState,
        imagePicker: imagePicker,
      ),
    );
  }

  @override
  State<TradeGearRegistrationSheet> createState() =>
      _TradeGearRegistrationSheetState();
}

class _TradeGearRegistrationSheetState
    extends State<TradeGearRegistrationSheet> {
  late final ImagePicker _picker;
  late final TextEditingController _toolsController;
  File? _capturedFile;
  String? _imageHash;
  bool _isSaving = false;
  bool _isCameraLaunching = false;

  @override
  void initState() {
    super.initState();
    _picker = widget.imagePicker ?? ImagePicker();
    final primary = widget.appState.primaryVehicle;
    _toolsController = TextEditingController(
      text: primary?.tradeToolsDescription ?? '',
    );
    if (primary?.tradeToolsPhotoPath != null) {
      _loadExistingPhoto(primary!.tradeToolsPhotoPath!, primary.tradeToolsImageHash);
    }
  }

  Future<void> _loadExistingPhoto(String path, String? hash) async {
    try {
      final f = File(path);
      if (await f.exists() && mounted) {
        setState(() {
          _capturedFile = f;
          _imageHash = hash;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _toolsController.dispose();
    super.dispose();
  }

  Future<void> _capturePhoto() async {
    if (_isCameraLaunching) return;
    _isCameraLaunching = true;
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
          evidenceType: EvidenceType.heavyToolsSetup,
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
          }
          return;
        }

        if (evidence != null && mounted) {
          setState(() {
            _capturedFile = File(evidence.storagePath);
            _imageHash = evidence.imageSha256;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(context, 'Camera unavailable', isError: true);
      }
    } finally {
      _isCameraLaunching = false;
    }
  }

  Future<void> _saveGearProfile() async {
    final text = _toolsController.text.trim();
    if (text.isEmpty) {
      AppToast.show(context, 'Describe your work tools', isError: true);
      return;
    }

    if (_capturedFile == null || _imageHash == null) {
      AppToast.show(context, 'Take a photo of tools', isError: true);
      return;
    }

    setState(() => _isSaving = true);
    HapticFeedback.heavyImpact();

    await widget.appState.saveTradeGearProfile(
      description: text,
      photoPath: _capturedFile!.path,
      imageHash: _imageHash!,
    );

    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: KeyboardInsetPadding(
        basePadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColor.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your Work Tools',
                        style: AppType.section.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Take one photo of your work gear in your vehicle. Your accountant uses this to prove why you need your vehicle for work travel.',
                        style: AppType.secondary,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x, color: AppColor.inkMuted, size: 20),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 18),

            GestureDetector(
              onTap: _capturePhoto,
              child: Container(
                height: 190,
                decoration: BoxDecoration(
                  color: AppColor.surfaceSunken,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _capturedFile != null
                        ? AppColor.positive
                        : AppColor.line,
                    width: _capturedFile != null ? 1.5 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: _capturedFile != null
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.file(
                            _capturedFile!,
                            cacheWidth: 960,
                            fit: BoxFit.cover,
                          ),
                          Positioned(
                            bottom: 10,
                            right: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(LucideIcons.camera,
                                      color: Colors.white, size: 14),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Retake Photo',
                                    style: AppType.navLabel.copyWith(
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            top: 10,
                            left: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColor.positive,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(LucideIcons.shieldCheck,
                                      color: Colors.white, size: 12),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Gear Photo Registered',
                                    style: AppType.navLabel.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColor.surfaceNavy.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              LucideIcons.camera,
                              color: AppColor.surfaceNavy,
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Take Photo of Work Tools',
                            style: AppType.bodyStrong.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Show tools loaded in ute tub, boot, or van',
                            style: AppType.navLabel.copyWith(
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 16),

            Text(
              'Tool description',
              style: AppType.secondary.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColor.ink,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _toolsController,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'e.g. Toolboxes, drop saw, ladder, nail guns',
                hintStyle: AppType.body.copyWith(color: AppColor.inkMuted),
                filled: true,
                fillColor: AppColor.surfaceSunken,
                contentPadding: const EdgeInsets.all(12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColor.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColor.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColor.surfaceNavy, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 20),

            TactilePrimaryButton(
              label: 'Save Tools & Evidence',
              isLoading: _isSaving,
              height: 48,
              baseColor: AppColor.positive,
              onPressed: _saveGearProfile,
            ),
          ],
        ),
      ),
      ),
    );
  }
}

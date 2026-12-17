import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/layout/viewport_budget.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_expense.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/layout/keyboard_inset_padding.dart';
import '../../widgets/tactile_primary_button.dart';
import 'receipt_inbox_screen.dart';
import 'receipt_capture_coordinator.dart';

/// Surface A (Unified Capture Sheet):
/// 1-tap receipt scan hero, batch/PDF secondary actions, and collapsible
/// Quick Manual Entry (No Receipt) fallback.
class ExpenseCaptureSheet extends StatefulWidget {
  final AppState appState;
  final VoidCallback? onScanReceipt;
  final VoidCallback? onBatchScan;
  final VoidCallback? onImportPdf;

  const ExpenseCaptureSheet({
    super.key,
    required this.appState,
    this.onScanReceipt,
    this.onBatchScan,
    this.onImportPdf,
  });

  static Future<void> show(
    BuildContext context,
    AppState appState, {
    VoidCallback? onScanReceipt,
    VoidCallback? onBatchScan,
    VoidCallback? onImportPdf,
  }) {
    return AppBottomSheet.show(
      context,
      builder: (ctx) => ExpenseCaptureSheet(
        appState: appState,
        onScanReceipt: onScanReceipt,
        onBatchScan: onBatchScan,
        onImportPdf: onImportPdf,
      ),
    );
  }

  @override
  State<ExpenseCaptureSheet> createState() => _ExpenseCaptureSheetState();
}

class _ExpenseCaptureSheetState extends State<ExpenseCaptureSheet> {
  final _amountController = TextEditingController();
  final _merchantController = TextEditingController();
  final _notesController = TextEditingController();

  ExpenseCategory _selectedCategory = ExpenseCategory.fuel;
  String? _receiptPhotoPath;
  double? _capturedLatitude;
  double? _capturedLongitude;
  bool? _manualExpandedOverride;

  @override
  void initState() {
    super.initState();
    unawaited(_captureCurrentLocation());
  }

  Future<void> _captureCurrentLocation() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return;
      }
      final position = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 4),
            ),
          );
      if (!mounted) return;
      setState(() {
        _capturedLatitude = position.latitude;
        _capturedLongitude = position.longitude;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _handleScanReceipt() {
    AppHaptic.light();
    if (widget.onScanReceipt != null) {
      widget.onScanReceipt!();
      return;
    }
    final navigator = Navigator.of(context);
    navigator.pop();
    ReceiptCaptureCoordinator.openCamera(navigator.context, widget.appState);
  }

  void _handleBatchScan() {
    AppHaptic.light();
    if (widget.onBatchScan != null) {
      widget.onBatchScan!();
      return;
    }
    final navigator = Navigator.of(context);
    navigator.pop();
    ReceiptCaptureCoordinator.openCamera(
      navigator.context,
      widget.appState,
      batchMode: true,
    );
  }

  void _handleImportPdf() {
    AppHaptic.light();
    if (widget.onImportPdf != null) {
      widget.onImportPdf!();
      return;
    }
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => ReceiptInboxScreen(appState: widget.appState),
      ),
    );
  }

  Future<void> _captureReceipt() async {
    HapticFeedback.mediumImpact();
    try {
      final picker = ImagePicker();
      final photo = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (photo != null && mounted) {
        setState(() {
          _receiptPhotoPath = photo.path;
        });
        AppToast.show(context, 'Receipt photo attached', isError: false);
      }
    } catch (e, stack) {
      debugPrint(
        '[ExpenseCaptureSheet] Warning taking receipt photo: $e\n$stack',
      );
    }
  }

  void _saveExpense() {
    final amount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim());
    if (amount == null || amount <= 0) {
      HapticFeedback.heavyImpact();
      AppToast.show(context, 'Enter a valid amount', isError: true);
      return;
    }

    final vehicle = widget.appState.primaryVehicle;
    final isCentsPerKm = vehicle?.taxMethod == TaxMethod.centsPerKm;
    final isCarRunningCost = _selectedCategory.isCarExpense;

    if (isCentsPerKm && isCarRunningCost) {
      final vehicleName = vehicle != null
          ? (vehicle.make.isNotEmpty
              ? vehicle.make
              : vehicle.vehicleType.displayName.toLowerCase())
          : 'vehicle';
      final rateCents =
          widget.appState.taxRuleService.getRateCentsForDate(DateTime.now());

      AppBottomSheet.show<void>(
        context,
        builder: (sheetCtx) => AppBottomSheet(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Running cost already covered',
                style: AppType.section,
              ),
              const SizedBox(height: S.sm),
              Text(
                'Your $vehicleName is claiming ${rateCents}c/km, which already includes fuel, servicing, and rego.\n\nWe will save this receipt to your Evidence Vault for audit records without double-claiming it.',
                style: AppType.body.copyWith(color: AppColor.inkMuted),
              ),
              const SizedBox(height: S.xl),
              TactilePrimaryButton(
                label: 'Save to Evidence Vault',
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  _commitSaveExpense(
                    amount,
                    isVaultOnly: true,
                    vaultReason: 'cents_per_km_running_cost',
                  );
                },
              ),
              const SizedBox(height: S.sm),
              TextButton(
                onPressed: () => Navigator.of(sheetCtx).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: AppColor.inkMuted,
                  minimumSize: const Size(0, 44),
                ),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      );
      return;
    }

    _commitSaveExpense(amount);
  }

  Future<void> _commitSaveExpense(
    double amount, {
    bool isVaultOnly = false,
    String? vaultReason,
  }) async {
    HapticFeedback.heavyImpact();
    final statutoryGst = (_selectedCategory == ExpenseCategory.fuel ||
            _selectedCategory == ExpenseCategory.maintenanceTyres ||
            _selectedCategory == ExpenseCategory.toolsMaterials ||
            _selectedCategory == ExpenseCategory.tollsParking)
        ? double.parse((amount / 11.0).toStringAsFixed(2))
        : null;

    final merchant = _merchantController.text.trim();
    final notes = _notesController.text.trim();

    final expense = VehicleExpense(
      id: 'exp_${DateTime.now().microsecondsSinceEpoch}',
      vehicleId: widget.appState.primaryVehicle?.id ?? 'default_vehicle',
      amount: amount,
      supplier: merchant.isNotEmpty ? merchant : null,
      gstAmount: statutoryGst,
      category: _selectedCategory,
      date: DateTime.now(),
      receiptPath: _receiptPhotoPath,
      notes: notes.isNotEmpty ? notes : null,
      isVaultOnly: isVaultOnly,
      vaultReason: vaultReason,
      captureLatitude: _capturedLatitude,
      captureLongitude: _capturedLongitude,
    );

    try {
      await widget.appState.saveWorkflowReceipt(expense);
      if (!mounted) return;
      AppToast.show(context, 'Expense saved', isError: false);
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      AppToast.show(context, error is FormatException
          ? error.message : 'Could not save expense. Try again.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColor.canvas,
        borderRadius: R.sheetTopR,
      ),
      child: KeyboardInsetPadding(
        basePadding: const EdgeInsets.fromLTRB(S.xl, S.lg, S.xl, S.xl),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final budget = ViewportBudget.fromConstraints(context, constraints);
            final isManualExpanded =
                _manualExpandedOverride ?? !budget.isCompact;

            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(S.sm),
                        decoration: BoxDecoration(
                          color: AppColor.surfaceMuted,
                          borderRadius: R.controlR,
                        ),
                        child: const Icon(
                          LucideIcons.receipt,
                          color: AppColor.surfaceNavy,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: S.md),
                      const Expanded(
                        child: Text(
                          'Capture expense',
                          style: AppType.section,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(
                          Icons.close_rounded,
                          color: AppColor.inkMuted,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: S.md),
                  TactilePrimaryButton(
                    label: 'Scan Receipt (1-Tap)',
                    leadingIcon: LucideIcons.scanLine,
                    baseColor: AppColor.brand,
                    onPressed: _handleScanReceipt,
                  ),
                  const SizedBox(height: S.sm),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _handleBatchScan,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            foregroundColor: AppColor.ink,
                            backgroundColor: AppColor.surface,
                            side: const BorderSide(color: AppColor.line),
                            shape: RoundedRectangleBorder(
                              borderRadius: R.controlR,
                            ),
                          ),
                          icon: const Icon(LucideIcons.layers, size: 16),
                          label: const Text('Batch Scan'),
                        ),
                      ),
                      const SizedBox(width: S.sm),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('import-pdf-invoice'),
                          onPressed: _handleImportPdf,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            foregroundColor: AppColor.ink,
                            backgroundColor: AppColor.surface,
                            side: const BorderSide(color: AppColor.line),
                            shape: RoundedRectangleBorder(
                              borderRadius: R.controlR,
                            ),
                          ),
                          icon: const Icon(LucideIcons.fileText, size: 16),
                          label: const Text('Import PDF'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: S.lg),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColor.surface,
                      borderRadius: R.cardR,
                      border: Border.all(color: AppColor.line),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: () {
                            AppHaptic.select();
                            setState(() {
                              _manualExpandedOverride = !isManualExpanded;
                            });
                          },
                          borderRadius: R.cardR,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: S.lg,
                              vertical: S.md,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  LucideIcons.penLine,
                                  size: 16,
                                  color: AppColor.inkMuted,
                                ),
                                const SizedBox(width: S.sm),
                                const Expanded(
                                  child: Text(
                                    'Quick Manual Entry (No Receipt)',
                                    style: AppType.cardTitle,
                                  ),
                                ),
                                Icon(
                                  isManualExpanded
                                      ? LucideIcons.chevronUp
                                      : LucideIcons.chevronDown,
                                  size: 18,
                                  color: AppColor.inkMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                        AnimatedCrossFade(
                          firstChild: const SizedBox.shrink(),
                          secondChild: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              S.lg,
                              0,
                              S.lg,
                              S.lg,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Divider(height: 1, color: AppColor.hairline),
                                const SizedBox(height: S.md),
                                TextField(
                                  controller: _amountController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  style: AppType.title.copyWith(
                                    fontFeatures: AppType.tabular,
                                  ),
                                  decoration: InputDecoration(
                                    prefixText: '\$AUD ',
                                    prefixStyle: AppType.cardTitle.copyWith(
                                      color: AppColor.inkMuted,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    labelText: 'Total paid',
                                    hintText: '0.00',
                                    hintStyle: AppType.numericHint(AppType.title),
                                    filled: true,
                                    fillColor: AppColor.canvas,
                                    border: OutlineInputBorder(
                                      borderRadius: R.controlR,
                                      borderSide: const BorderSide(
                                        color: AppColor.line,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: S.md),
                                const Text(
                                  'Category',
                                  style: AppType.eyebrow,
                                ),
                                const SizedBox(height: S.sm),
                                Wrap(
                                  spacing: S.sm,
                                  runSpacing: S.xs,
                                  children: [
                                    for (final category in ExpenseCategory.values)
                                      ChoiceChip(
                                        label: Text(category.displayName),
                                        selected: _selectedCategory == category,
                                        onSelected: (_) {
                                          AppHaptic.select();
                                          setState(() {
                                            _selectedCategory = category;
                                          });
                                        },
                                        selectedColor: AppColor.brandTint,
                                        backgroundColor: AppColor.surfaceMuted,
                                        labelStyle: AppType.secondary.copyWith(
                                          color: _selectedCategory == category
                                              ? AppColor.brand
                                              : AppColor.ink,
                                          fontWeight:
                                              _selectedCategory == category
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                        ),
                                        side: BorderSide(
                                          color: _selectedCategory == category
                                              ? AppColor.brand
                                              : AppColor.hairline,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: S.md),
                                TextField(
                                  controller: _merchantController,
                                  textCapitalization: TextCapitalization.words,
                                  style: AppType.body,
                                  decoration: InputDecoration(
                                    labelText: 'Merchant (optional)',
                                    hintText: 'e.g. BP, Bunnings, Repco',
                                    filled: true,
                                    fillColor: AppColor.canvas,
                                    border: OutlineInputBorder(
                                      borderRadius: R.controlR,
                                      borderSide: const BorderSide(
                                        color: AppColor.line,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: S.sm),
                                TextField(
                                  controller: _notesController,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  style: AppType.body,
                                  decoration: InputDecoration(
                                    labelText: 'Note (optional)',
                                    hintText: 'Job site or purpose',
                                    filled: true,
                                    fillColor: AppColor.canvas,
                                    border: OutlineInputBorder(
                                      borderRadius: R.controlR,
                                      borderSide: const BorderSide(
                                        color: AppColor.line,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: S.md),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    side: BorderSide(
                                      color: _receiptPhotoPath != null
                                          ? AppColor.positive
                                          : AppColor.line,
                                      width: 1.5,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: R.controlR,
                                    ),
                                    backgroundColor: _receiptPhotoPath != null
                                        ? AppColor.positiveTint
                                        : AppColor.surface,
                                  ),
                                  onPressed: _captureReceipt,
                                  icon: Icon(
                                    _receiptPhotoPath != null
                                        ? LucideIcons.circleCheck
                                        : LucideIcons.camera,
                                    color: _receiptPhotoPath != null
                                        ? AppColor.positive
                                        : AppColor.ink,
                                    size: 18,
                                  ),
                                  label: Text(
                                    _receiptPhotoPath != null
                                        ? 'Receipt attached'
                                        : 'Attach photo (optional)',
                                    style: AppType.bodyStrong.copyWith(
                                      color: _receiptPhotoPath != null
                                          ? AppColor.positive
                                          : AppColor.ink,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: S.md),
                                TactilePrimaryButton(
                                  label: 'Save expense',
                                  onPressed: _saveExpense,
                                ),
                              ],
                            ),
                          ),
                          crossFadeState: isManualExpanded
                              ? CrossFadeState.showSecond
                              : CrossFadeState.showFirst,
                          duration: AppMotion.respecting(
                            context,
                            AppMotion.state,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

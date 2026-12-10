import 'dart:async';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_expense.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/tactile_primary_button.dart';

/// EXPENSES UI (Layer 2):
/// 5-second quick capture sheet for vehicle receipts and expenses
class ExpenseCaptureSheet extends StatefulWidget {
  final AppState appState;

  const ExpenseCaptureSheet({super.key, required this.appState});

  static Future<void> show(BuildContext context, AppState appState) {
    return AppBottomSheet.show(
      context,
      builder: (ctx) => ExpenseCaptureSheet(appState: appState),
    );
  }

  @override
  State<ExpenseCaptureSheet> createState() => _ExpenseCaptureSheetState();
}

class _ExpenseCaptureSheetState extends State<ExpenseCaptureSheet> {
  final _amountController = TextEditingController();
  final _notesController = TextEditingController();
  ExpenseCategory _selectedCategory = ExpenseCategory.fuel;
  String? _receiptPhotoPath;
  String? _selectedTripId;
  double? _capturedLatitude;
  double? _capturedLongitude;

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
    _notesController.dispose();
    super.dispose();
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
          '[ExpenseCaptureSheet] Warning taking receipt photo: $e\n$stack');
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

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Fuel already covered',
              style: AppType.section.copyWith(fontWeight: FontWeight.w900)),
          content: Text(
            'Your $vehicleName is claiming ${rateCents}c/km, which already includes fuel and servicing.\n\nWe\'ll save the receipt for your records without claiming it twice.',
            style: AppType.body.copyWith(height: 1.45, color: AppColor.ink),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop(); // Dismiss confirmation dialog
                Navigator.of(context).pop(); // Close sheet without saving
              },
              child: const Text('Cancel',
                  style: TextStyle(
                      color: AppColor.inkMuted, fontWeight: FontWeight.w700)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColor.surfaceNavy,
                foregroundColor: AppColor.onNavy,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                _commitSaveExpense(amount,
                    isVaultOnly: true,
                    vaultReason: 'cents_per_km_running_cost');
              },
              child: const Text('Save Receipt',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
      return;
    }

    _commitSaveExpense(amount);
  }

  void _commitSaveExpense(double amount,
      {bool isVaultOnly = false, String? vaultReason}) {
    HapticFeedback.heavyImpact();
    final statutoryGst = (_selectedCategory == ExpenseCategory.fuel ||
            _selectedCategory == ExpenseCategory.maintenanceTyres ||
            _selectedCategory == ExpenseCategory.toolsMaterials ||
            _selectedCategory == ExpenseCategory.tollsParking)
        ? double.parse((amount / 11.0).toStringAsFixed(2))
        : null;

    final expense = VehicleExpense(
      id: 'exp_${DateTime.now().millisecondsSinceEpoch}',
      vehicleId: widget.appState.primaryVehicle?.id ?? 'default_vehicle',
      amount: amount,
      gstAmount: statutoryGst,
      category: _selectedCategory,
      date: DateTime.now(),
      receiptPath: _receiptPhotoPath,
      notes: _notesController.text.trim().isNotEmpty
          ? _notesController.text.trim()
          : null,
      linkedTripId: _selectedTripId,
      isVaultOnly: isVaultOnly,
      vaultReason: vaultReason,
      captureLatitude: _capturedLatitude,
      captureLongitude: _capturedLongitude,
    );

    widget.appState.recordExpense(expense);
    Navigator.of(context).pop();
    AppToast.show(context, 'Receipt saved to Vault', isError: false);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: AppColor.canvas,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColor.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.receipt,
                    color: AppColor.surfaceNavy, size: 20),
              ),
              const SizedBox(width: 10),
              const Text(
                'Record Vehicle Expense',
                style: AppType.section,
              ),
              const Spacer(),
              IconButton(
                icon:
                    const Icon(Icons.close_rounded, color: AppColor.inkMuted),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 16),

          TextField(
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: AppType.title,
            decoration: InputDecoration(
              prefixText: '\$AUD ',
              prefixStyle: AppType.cardTitle
                  .copyWith(color: AppColor.inkMuted, fontWeight: FontWeight.w500),
              labelText: 'Expense Total',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColor.line)),
            ),
          ),
          const SizedBox(height: 12),

          DropdownButtonFormField<ExpenseCategory>(
            initialValue: _selectedCategory,
            items: [
              DropdownMenuItem(
                value: ExpenseCategory.fuel,
                child: Row(
                  children: [
                    const Icon(LucideIcons.fuel,
                        size: 16, color: AppColor.positive),
                    const SizedBox(width: 8),
                    Text(ExpenseCategory.fuel.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              DropdownMenuItem(
                value: ExpenseCategory.maintenanceTyres,
                child: Row(
                  children: [
                    const Icon(LucideIcons.wrench,
                        size: 16, color: AppColor.surfaceNavy),
                    const SizedBox(width: 8),
                    Text(ExpenseCategory.maintenanceTyres.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              DropdownMenuItem(
                value: ExpenseCategory.rego,
                child: Row(
                  children: [
                    const Icon(LucideIcons.fileText,
                        size: 16, color: AppColor.surfaceNavy),
                    const SizedBox(width: 8),
                    Text(ExpenseCategory.rego.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              DropdownMenuItem(
                value: ExpenseCategory.insurance,
                child: Row(
                  children: [
                    const Icon(LucideIcons.shieldCheck,
                        size: 16, color: AppColor.surfaceNavy),
                    const SizedBox(width: 8),
                    Text(ExpenseCategory.insurance.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              DropdownMenuItem(
                value: ExpenseCategory.tollsParking,
                child: Row(
                  children: [
                    const Icon(LucideIcons.parkingSquare,
                        size: 16, color: AppColor.attentionStrong),
                    const SizedBox(width: 8),
                    Text(ExpenseCategory.tollsParking.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              DropdownMenuItem(
                value: ExpenseCategory.toolsMaterials,
                child: Row(
                  children: [
                    const Icon(LucideIcons.hammer,
                        size: 16, color: AppColor.inkMuted),
                    const SizedBox(width: 8),
                    Text(ExpenseCategory.toolsMaterials.displayName,
                        style: const TextStyle(color: AppColor.inkMuted)),
                  ],
                ),
              ),
              DropdownMenuItem(
                value: ExpenseCategory.interest,
                child: Row(
                  children: [
                    const Icon(LucideIcons.percent,
                        size: 16, color: AppColor.inkMuted),
                    const SizedBox(width: 8),
                    Text(ExpenseCategory.interest.displayName,
                        style: const TextStyle(color: AppColor.inkMuted)),
                  ],
                ),
              ),
              DropdownMenuItem(
                value: ExpenseCategory.otherBusiness,
                child: Row(
                  children: [
                    const Icon(LucideIcons.moreHorizontal,
                        size: 16, color: AppColor.inkMuted),
                    const SizedBox(width: 8),
                    Text(ExpenseCategory.otherBusiness.displayName,
                        style: const TextStyle(color: AppColor.inkMuted)),
                  ],
                ),
              ),
            ],
            onChanged: (cat) {
              if (cat != null) setState(() => _selectedCategory = cat);
            },
            decoration: InputDecoration(
              labelText: 'ATO Statutory Category',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColor.line)),
            ),
          ),
          const SizedBox(height: 12),

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              side: BorderSide(
                color: _receiptPhotoPath != null
                    ? AppColor.positive
                    : AppColor.line,
                width: 1.5,
              ),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              backgroundColor: _receiptPhotoPath != null
                  ? AppColor.positiveTint
                  : Colors.white,
            ),
            onPressed: _captureReceipt,
            icon: Icon(
              _receiptPhotoPath != null
                  ? LucideIcons.checkCircle2
                  : LucideIcons.camera,
              color:
                  _receiptPhotoPath != null ? AppColor.positive : AppColor.ink,
              size: 20,
            ),
            label: Text(
              _receiptPhotoPath != null
                  ? 'Receipt Attached (Audit Proof)'
                  : 'Snap Receipt Photo (Optional)',
              style: AppType.bodyStrong.copyWith(
                color: _receiptPhotoPath != null
                    ? AppColor.positive
                    : AppColor.ink,
              ),
            ),
          ),
          const SizedBox(height: 20),

          TactilePrimaryButton(
            label: 'Save Expense to Evidence Vault',
            onPressed: _saveExpense,
          ),
        ],
      ),
    );
  }
}

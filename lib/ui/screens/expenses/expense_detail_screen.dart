import '../../widgets/adaptive_row.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/trip.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_expense.dart';
import '../../../services/evidence/evidence_auto_match_engine.dart';
import '../../../services/ocr/receipt_audit_service.dart';
import '../../../services/ocr/receipt_intelligence_service.dart';
import '../../../services/ocr/receipt_pre_db_validator.dart';
import '../../../services/receipts/receipt_workflow_policy.dart';
import '../../../services/scanner/document_scanner_service.dart';
import '../../../services/tax/ato_tax_period_engine.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/tactile_primary_button.dart';
import 'widgets/expense_core_form.dart';
import 'widgets/expense_evidence_header.dart';
import 'widgets/expense_tax_details_section.dart';

/// Screen 10: Expense Detail & Substantiation
/// Allows entering and saving real vehicle expenses with receipt evidence.
class ExpenseDetailScreen extends StatefulWidget {
  final AppState appState;
  final String merchant;
  final double amount;
  final String categoryName;
  final DateTime receiptDate;
  final String? receiptImagePath;
  final ReceiptOcrResult? receiptOcrResult;
  final VehicleExpense? existingExpense;
  final String? initialLinkedTripId;
  final String? suggestedTripId;
  final String? suggestionReason;
  final String? autoMatchReason;
  final DocumentScannerService? documentScanner;
  final ReceiptAuditService? receiptAuditService;
  final Future<void> Function(VehicleExpense)? onSaveDraft;
  final bool purchaseDateUnknown;

  const ExpenseDetailScreen({
    super.key,
    required this.appState,
    this.merchant = '',
    this.amount = 0.0,
    this.categoryName = 'Materials',
    required this.receiptDate,
    this.receiptImagePath,
    this.receiptOcrResult,
    this.existingExpense,
    this.initialLinkedTripId,
    this.suggestedTripId,
    this.suggestionReason,
    this.autoMatchReason,
    this.documentScanner,
    this.receiptAuditService,
    this.onSaveDraft,
    this.purchaseDateUnknown = false,
  });

  static Future<void> show(BuildContext context,
      {required AppState appState,
      required VehicleExpense expense,
      String? suggestedTripId,
      String? suggestionReason}) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExpenseDetailScreen(
          appState: appState,
          merchant:
              expense.supplier ?? expense.notes ?? expense.category.displayName,
          amount: expense.amount,
          categoryName: expense.category.displayName,
          receiptDate: expense.date,
          receiptImagePath: expense.receiptPath,
          existingExpense: expense,
          suggestedTripId: suggestedTripId,
          suggestionReason: suggestionReason,
        ),
      ),
    );
  }

  @override
  State<ExpenseDetailScreen> createState() => _ExpenseDetailScreenState();
}

class _ExpenseDetailScreenState extends State<ExpenseDetailScreen> {
  final ReceiptIntelligenceService _receiptIntelligence =
      const ReceiptIntelligenceService();
  late final ReceiptAuditService _receiptAuditService =
      widget.receiptAuditService ?? const ReceiptAuditService();
  final ReceiptPreDbValidator _preDbValidator = const ReceiptPreDbValidator();

  late TextEditingController _merchantController;
  late TextEditingController _amountController;
  late TextEditingController _gstController;
  late TextEditingController _notesController;
  late TextEditingController _abnController;
  late TextEditingController _invoiceController;
  String? _currency;
  bool _replacementReviewed = false;
  late ExpenseCategory _selectedCategory;
  late DateTime _selectedDate;
  List<ReceiptAllocation> _allocations = [];
  int _allocationRevision = 0;
  String? _vehicleId;
  bool _categoryConfirmed = false;
  bool _isSaving = false;
  bool _confirmedByUser = false;
  bool _dateNeedsReview = false;
  bool _detailsChanged = false;
  bool _pickingReceipt = false;
  String? _imagePath;
  bool _isVaultOnly = false;
  String? _vaultReason;
  String? _linkedTripId;
  String? _suggestedTripId;
  String? _autoMatchReason;
  double? _capturedLatitude;
  double? _capturedLongitude;

  @override
  void initState() {
    super.initState();
    _capturedLatitude = widget.existingExpense?.captureLatitude;
    _capturedLongitude = widget.existingExpense?.captureLongitude;
    _vehicleId =
        widget.existingExpense?.vehicleId ?? widget.appState.primaryVehicle?.id;
    _allocations = List.of(widget.existingExpense?.allocations ?? []);
    _merchantController = TextEditingController(text: widget.merchant);
    _amountController = TextEditingController(
      text: widget.amount > 0 ? widget.amount.toStringAsFixed(2) : '',
    );
    final initialGst =
        widget.existingExpense?.gstAmount ?? widget.receiptOcrResult?.gstAmount;
    _gstController = TextEditingController(
      text: initialGst != null ? initialGst.toStringAsFixed(2) : '',
    );
    _notesController =
        TextEditingController(text: widget.existingExpense?.notes ?? '');
    _abnController = TextEditingController(
        text: widget.existingExpense?.supplierAbn ??
            widget.receiptOcrResult?.abn ??
            '');
    _invoiceController = TextEditingController(
        text: widget.existingExpense?.invoiceNumber ??
            widget.receiptOcrResult?.invoiceNumber ??
            '');
    _currency = widget.existingExpense != null
        ? widget.existingExpense!.currency
        : widget.receiptOcrResult?.currency ??
            (widget.receiptOcrResult == null ? 'AUD' : null);
    _abnController.addListener(_onFieldChanged);
    _invoiceController.addListener(_onFieldChanged);
    _selectedCategory = widget.existingExpense?.category ??
        widget.receiptOcrResult?.category ??
        _resolveInitialCategory();
    _selectedDate = widget.existingExpense?.date ?? widget.receiptDate;
    _dateNeedsReview = widget.purchaseDateUnknown ||
        (widget.receiptOcrResult?.dateNeedsReview ?? false);
    _imagePath = widget.existingExpense?.receiptPath ?? widget.receiptImagePath;
    _isVaultOnly = widget.existingExpense?.isVaultOnly ?? false;
    _vaultReason = widget.existingExpense?.vaultReason;
    _linkedTripId = widget.existingExpense?.linkedTripId;
    _suggestedTripId = widget.suggestedTripId ??
        (widget.existingExpense == null ? widget.initialLinkedTripId : null);
    _autoMatchReason = widget.suggestionReason ?? widget.autoMatchReason;
    if (_suggestedTripId != null && _eligibleTrip(_suggestedTripId) == null) {
      _suggestedTripId = null;
      _autoMatchReason = null;
    }
    _categoryConfirmed = widget.existingExpense != null;

    _amountController.addListener(_onFieldChanged);
    _gstController.addListener(_onFieldChanged);
    _merchantController.addListener(_onFieldChanged);
    _notesController.addListener(_onFieldChanged);

    _checkAutoTripSuggestion();
    if (widget.existingExpense == null) {
      unawaited(_captureCurrentLocation());
    }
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
        _refreshTripSuggestion();
      });
    } catch (_) {}
  }

  bool _isEligibleTrip(Trip trip) =>
      !_selectedCategory.isCarExpense &&
      !trip.isDeleted &&
      _vehicleId != null &&
      trip.vehicleId == _vehicleId &&
      trip.classification != TripClassification.personal &&
      const AtoTaxPeriodEngine()
          .forDate(_selectedDate)
          .containsExpenseDate(trip.date);

  Trip? _eligibleTrip(String? id) => widget.appState.trips
      .where((trip) => trip.id == id && _isEligibleTrip(trip))
      .firstOrNull;

  void _refreshTripSuggestion() {
    _suggestedTripId = null;
    _autoMatchReason = null;
    _checkAutoTripSuggestion();
  }

  void _checkAutoTripSuggestion() {
    if (_linkedTripId == null && _suggestedTripId == null) {
      final parsedAmount = double.tryParse(
            _amountController.text.replaceAll(',', '').trim(),
          ) ??
          widget.amount;
      final tempExpense = VehicleExpense(
        id: widget.existingExpense?.id ?? 'temp_suggest_exp',
        vehicleId: _vehicleId ?? '',
        amount: parsedAmount,
        category: _selectedCategory,
        date: _selectedDate,
        notes: _notesController.text.trim().isNotEmpty
            ? _notesController.text.trim()
            : _merchantController.text.trim(),
        captureLatitude: _capturedLatitude,
        captureLongitude: _capturedLongitude,
      );
      final match = EvidenceAutoMatchEngine.findBestMatchingTrip(
        expense: tempExpense,
        candidateTrips: widget.appState.trips.where(_isEligibleTrip).toList(),
        receiptLatitude: tempExpense.captureLatitude,
        receiptLongitude: tempExpense.captureLongitude,
      );
      if (match != null && match.confidenceScore >= 0.80) {
        _suggestedTripId = match.trip.id;
        _autoMatchReason = match.matchReason;
      }
    }
  }

  void _onFieldChanged() {
    if (mounted) {
      setState(() {
        _confirmedByUser = false;
        _detailsChanged = true;
        _refreshTripSuggestion();
      });
    }
  }

  ExpenseCategory _resolveInitialCategory() {
    final source =
        '${widget.categoryName}\n${widget.merchant}\n${widget.existingExpense?.notes ?? ''}';
    final match = _receiptIntelligence.classify(source);
    return match.category;
  }

  final ValueNotifier<int> _allocationSheetTick = ValueNotifier<int>(0);

  @override
  void dispose() {
    _amountController.removeListener(_onFieldChanged);
    _gstController.removeListener(_onFieldChanged);
    _merchantController.removeListener(_onFieldChanged);
    _notesController.removeListener(_onFieldChanged);
    _merchantController.dispose();
    _amountController.dispose();
    _gstController.dispose();
    _notesController.dispose();
    _abnController.dispose();
    _invoiceController.dispose();
    _allocationSheetTick.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    HapticFeedback.selectionClick();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(DateTime(2020)) ||
              _selectedDate.isAfter(DateTime.now().add(const Duration(days: 1)))
          ? DateTime.now()
          : _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColor.surfaceNavy,
              onPrimary: Colors.white,
              onSurface: AppColor.ink,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _refreshTripSuggestion();
        _dateNeedsReview = false;
        _confirmedByUser = false;
        _detailsChanged = true;
      });
    }
  }

  Future<void> _attachReceipt() async {
    if (_pickingReceipt || _isSaving) return;
    final source = await AppBottomSheet.show<String>(
      context,
      builder: (context) => AppBottomSheet(
        showDragHandle: false,
        padding: EdgeInsets.zero,
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('Scan receipt'),
              onTap: () => Navigator.of(context).pop('scan'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose receipt photo'),
              onTap: () => Navigator.of(context).pop('gallery'),
            ),
          ]),
        ),
      ),
    );
    if (source == null || !mounted) return;
    setState(() => _pickingReceipt = true);
    try {
      final scanner = widget.documentScanner ?? DocumentScannerService();
      final path = source == 'scan'
          ? await scanner.scanDocument()
          : await scanner.pickFromGallery();
      if (path == null || !mounted) return;
      final file = File(path);
      if (!await file.exists() || await file.length() == 0) {
        throw const FormatException('The receipt photo could not be read.');
      }
      if (!mounted) return;
      setState(() {
        _imagePath = path;
        _replacementReviewed = true;
        _confirmedByUser = false;
        _detailsChanged = true;
      });
    } catch (_) {
      if (mounted) {
        AppToast.show(context, 'Could not attach receipt', isError: true);
      }
    } finally {
      if (mounted) setState(() => _pickingReceipt = false);
    }
  }

  String? get _allocationError => VehicleExpense(
          id: 'review',
          vehicleId: _vehicleId ?? '',
          amount: double.tryParse(
                  _amountController.text.replaceAll(',', '').trim()) ??
              0,
          gstAmount:
              double.tryParse(_gstController.text.replaceAll(',', '').trim()),
          category: _selectedCategory,
          date: _selectedDate,
          allocations: _allocations)
      .allocationError;

  void _changeAllocation(int index,
      {String? description,
      double? amount,
      double? gst,
      bool clearGst = false,
      AllocationPurpose? purpose,
      ExpenseCategory? category}) {
    final old = _allocations[index];
    setState(() {
      _allocations[index] = ReceiptAllocation(
          description: description ?? old.description,
          amount: amount ?? old.amount,
          gstAmount: clearGst ? null : gst ?? old.gstAmount,
          purpose: purpose ?? old.purpose,
          category: category ?? old.category);
      _confirmedByUser = false;
      _detailsChanged = true;
    });
  }

  Widget _buildAllocationEditor() {
    final totalReceiptAmount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
            0.0;
    final allocatedTotal = _allocations.fold(
        0.0, (sum, l) => sum + (l.amount.isFinite ? l.amount : 0.0));
    final work = _allocations
        .where((l) => l.purpose == AllocationPurpose.work)
        .fold(0.0, (sum, l) => sum + (l.amount.isFinite ? l.amount : 0.0));
    final private = _allocations
        .where((l) => l.purpose == AllocationPurpose.private)
        .fold(0.0, (sum, l) => sum + (l.amount.isFinite ? l.amount : 0.0));

    final totalCents = (totalReceiptAmount * 100).round();
    final allocatedCents = (allocatedTotal * 100).round();
    final differenceCents = totalCents - allocatedCents;
    final remainingDiff = differenceCents / 100.0;
    final isBalanced = _allocations.isNotEmpty && differenceCents == 0;

    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _allocations.isEmpty
              ? AppColor.line
              : (isBalanced ? AppColor.positive : Colors.amber.shade700),
          width: isBalanced ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text('What belongs to work / vehicle?',
                    style: AppType.cardTitle),
              ),
              if (_allocations.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isBalanced
                        ? AppColor.positive.withValues(alpha: 0.12)
                        : Colors.amber.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isBalanced
                        ? 'Balanced 100%'
                        : (remainingDiff > 0
                            ? 'Rem: \$${remainingDiff.toStringAsFixed(2)}'
                            : 'Exceeded: \$${(-remainingDiff).toStringAsFixed(2)}'),
                    style: AppType.navLabel.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isBalanced
                          ? AppColor.positive
                          : Colors.amber.shade900,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Keep the full receipt. Separate personal purchases before calculating business use.',
            style: AppType.secondary,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_allocations.isEmpty)
                TextButton.icon(
                  key: const ValueKey('split-receipt'),
                  icon: const Icon(Icons.call_split),
                  label: const Text('Separate personal / work items'),
                  onPressed: _isSaving
                      ? null
                      : () {
                          setState(() {
                            _allocations = [
                              ReceiptAllocation(
                                  description: 'Receipt items',
                                  amount: double.tryParse(_amountController.text
                                          .replaceAll(',', '')
                                          .trim()) ??
                                      0,
                                  purpose: AllocationPurpose.unresolved,
                                  category: _selectedCategory)
                            ];
                            _confirmedByUser = false;
                            _detailsChanged = true;
                          });
                          _allocationSheetTick.value++;
                        },
                ),
              ActionChip(
                key: const ValueKey('preset-100-work'),
                avatar: const Icon(Icons.business_center, size: 16),
                label: const Text('100% Work'),
                backgroundColor: _allocations.length == 1 &&
                        _allocations.first.purpose == AllocationPurpose.work
                    ? AppColor.positive.withValues(alpha: 0.15)
                    : Colors.grey.shade100,
                onPressed: _isSaving
                    ? null
                    : () {
                        setState(() {
                          _allocations = [
                            ReceiptAllocation(
                              description: _selectedCategory.displayName,
                              amount: totalReceiptAmount,
                              purpose: AllocationPurpose.work,
                              category: _selectedCategory,
                            ),
                          ];
                          _confirmedByUser = false;
                          _detailsChanged = true;
                        });
                      },
              ),
              ActionChip(
                key: const ValueKey('preset-split-snack'),
                avatar: const Icon(Icons.remove_circle_outline, size: 16),
                label: const Text('Deduct Personal Items'),
                backgroundColor: Colors.grey.shade100,
                onPressed: _isSaving
                    ? null
                    : () {
                        setState(() {
                          final defaultWork = (totalReceiptAmount > 10)
                              ? (totalReceiptAmount - 10)
                              : totalReceiptAmount;
                          final defaultPrivate =
                              totalReceiptAmount - defaultWork;
                          _allocations = [
                            ReceiptAllocation(
                              description: 'Work items',
                              amount:
                                  double.parse(defaultWork.toStringAsFixed(2)),
                              purpose: AllocationPurpose.work,
                              category: _selectedCategory,
                            ),
                            ReceiptAllocation(
                              description: 'Personal items (Drink/Food/Etc)',
                              amount: double.parse(
                                  defaultPrivate.toStringAsFixed(2)),
                              purpose: AllocationPurpose.private,
                            ),
                          ];
                          _confirmedByUser = false;
                          _detailsChanged = true;
                        });
                      },
              ),
              if (_allocations.isNotEmpty)
                ActionChip(
                  key: const ValueKey('preset-clear-splits'),
                  avatar: const Icon(Icons.refresh, size: 16),
                  label: const Text('Reset'),
                  backgroundColor: Colors.grey.shade100,
                  onPressed: _isSaving
                      ? null
                      : () {
                          setState(() {
                            _allocations = [];
                            _confirmedByUser = false;
                            _detailsChanged = true;
                          });
                        },
                ),
            ],
          ),
          if (_allocations.isNotEmpty) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: [
                    if (work > 0 && totalReceiptAmount > 0)
                      Expanded(
                        flex: ((work / totalReceiptAmount) * 100)
                            .round()
                            .clamp(1, 100),
                        child: Container(color: AppColor.positive),
                      ),
                    if (private > 0 && totalReceiptAmount > 0)
                      Expanded(
                        flex: ((private / totalReceiptAmount) * 100)
                            .round()
                            .clamp(1, 100),
                        child: Container(color: Colors.blueGrey),
                      ),
                    if (remainingDiff > 0 && totalReceiptAmount > 0)
                      Expanded(
                        flex: ((remainingDiff / totalReceiptAmount) * 100)
                            .round()
                            .clamp(1, 100),
                        child: Container(color: Colors.amber.shade400),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Work: \$${work.toStringAsFixed(2)}',
                  style: AppType.navLabel.copyWith(
                      color: AppColor.positive),
                ),
                Text(
                  'Personal: \$${private.toStringAsFixed(2)}',
                  style: AppType.navLabel.copyWith(
                      color: Colors.blueGrey),
                ),
                Text(
                  'Total: \$${totalReceiptAmount.toStringAsFixed(2)}',
                  style: AppType.navLabel.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColor.ink),
                ),
              ],
            ),
          ],
          for (var i = 0; i < _allocations.length; i++) ...[
            const Divider(height: 28),
            TextFormField(
                key: ValueKey('allocation-description-$i-$_allocationRevision'),
                initialValue: _allocations[i].description,
                decoration: InputDecoration(labelText: 'Item ${i + 1} Name'),
                onChanged: (v) => _changeAllocation(i, description: v)),
            const SizedBox(height: 12),
            TextFormField(
                key: ValueKey('allocation-amount-$i-$_allocationRevision'),
                initialValue: _allocations[i].amount > 0
                    ? _allocations[i].amount.toStringAsFixed(2)
                    : '',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Item amount (AUD)', prefixText: '\$ '),
                onChanged: (v) => _changeAllocation(i,
                    amount: double.tryParse(v.replaceAll(',', '').trim()) ??
                        double.nan)),
            const SizedBox(height: 12),
            DropdownButtonFormField<AllocationPurpose>(
                key: ValueKey('allocation-purpose-$i'),
                initialValue: _allocations[i].purpose,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Use'),
                items: const [
                  DropdownMenuItem(
                      value: AllocationPurpose.work,
                      child: Text('Vehicle / work')),
                  DropdownMenuItem(
                      value: AllocationPurpose.private,
                      child: Text('Personal — excluded')),
                  DropdownMenuItem(
                      value: AllocationPurpose.unresolved,
                      child: Text('Not sure — excluded'))
                ],
                onChanged: (v) {
                  if (v != null) _changeAllocation(i, purpose: v);
                }),
            if (_allocations[i].purpose != AllocationPurpose.private &&
                _receiptIntelligence
                    .isLikelyPersonalItem(_allocations[i].description)) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  key: ValueKey('mark-private-chip-$i'),
                  avatar: const Icon(Icons.person_outline,
                      size: 16, color: Colors.blueGrey),
                  label: const Text('Mark as Private'),
                  backgroundColor: Colors.blueGrey.shade50,
                  onPressed: () {
                    HapticFeedback.mediumImpact();
                    _changeAllocation(i, purpose: AllocationPurpose.private);
                  },
                ),
              ),
            ],
            if (_allocations[i].purpose == AllocationPurpose.work) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<ExpenseCategory>(
                  key: ValueKey('allocation-category-$i'),
                  initialValue: _allocations[i].category ?? _selectedCategory,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Item category'),
                  items: ExpenseCategory.values
                      .map((c) => DropdownMenuItem(
                          value: c, child: Text(c.displayName)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) _changeAllocation(i, category: v);
                  }),
            ],
            const SizedBox(height: 12),
            TextFormField(
                key: ValueKey('allocation-gst-$i-$_allocationRevision'),
                initialValue:
                    _allocations[i].gstAmount?.toStringAsFixed(2) ?? '',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Item GST (if shown)',
                    hintText: 'Leave blank if unknown'),
                onChanged: (v) => _changeAllocation(i,
                    clearGst: v.trim().isEmpty,
                    gst: double.tryParse(v.replaceAll(',', '').trim()) ??
                        double.nan)),
            if (_allocations.length > 1)
              Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                      icon: const Icon(Icons.delete_outline, size: 16),
                      label: const Text('Remove item'),
                      onPressed: () {
                        setState(() {
                          _allocations.removeAt(i);
                          _allocationRevision++;
                          _confirmedByUser = false;
                          _detailsChanged = true;
                        });
                      })),
          ],
          if (_allocations.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('add-receipt-item'),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add item'),
                    onPressed: () {
                      setState(() {
                        _allocations.add(const ReceiptAllocation(
                            description: '',
                            amount: 0,
                            purpose: AllocationPurpose.unresolved));
                        _confirmedByUser = false;
                        _detailsChanged = true;
                      });
                      _allocationSheetTick.value++;
                    },
                  ),
                ),
                if (remainingDiff > 0) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('auto-balance-remaining'),
                      icon: const Icon(Icons.auto_fix_high, size: 16),
                      label: Text(
                          '+\$${remainingDiff.toStringAsFixed(2)} Personal'),
                      onPressed: () {
                        setState(() {
                          _allocations.add(ReceiptAllocation(
                            description: 'Personal remaining balance',
                            amount: remainingDiff,
                            purpose: AllocationPurpose.private,
                          ));
                          _confirmedByUser = false;
                          _detailsChanged = true;
                        });
                      },
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _allocationError ?? 'Items balance perfectly with receipt total.',
              style: AppType.secondary.copyWith(
                fontWeight: FontWeight.w600,
                color: _allocationError == null
                    ? AppColor.positive
                    : AppColor.critical,
              ),
            ),
          ],
        ],
      ),
    );
  }

  ReceiptValidationResult _evaluateValidation() {
    final amt =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
            0.0;
    final gst = double.tryParse(_gstController.text.replaceAll(',', '').trim());
    final rawText = widget.receiptOcrResult?.rawText ??
        widget.existingExpense?.receiptAudit?.rawOcrText ??
        _notesController.text.trim();
    final ocr = ReceiptOcrResult(
      merchant: _merchantController.text.trim(),
      amount: amt,
      gstAmount: gst,
      abn: _abnController.text.trim(),
      currency: _currency,
      date: _selectedDate,
      dateNeedsReview: _dateNeedsReview,
      lineObservations: widget.receiptOcrResult?.lineObservations ?? const [],
      category: _selectedCategory,
      confidence: widget.receiptOcrResult?.confidence ?? 0.9,
      evidence: widget.receiptOcrResult?.evidence ?? const [],
      rawText: rawText,
    );
    final existingReceipts = widget.appState.expenses
        .where((e) => !e.isDeleted && e.id != widget.existingExpense?.id)
        .map((e) => ReceiptFingerprint(
              merchant: e.supplier ?? '',
              amount: e.amount,
              date: e.date,
            ))
        .toList(growable: false);
    return _preDbValidator.validateAndSanitize(
      ocrResult: ocr,
      logbookStartDate: widget.appState.vehicles
          .where((v) => v.id == _vehicleId)
          .firstOrNull
          ?.logbookStartDate,
      existingReceipts: existingReceipts,
    );
  }

  void _showTacticalGuidanceSheet({
    required BuildContext context,
    required String title,
    required String explanation,
    required String primaryLabel,
    required VoidCallback onPrimary,
    String? secondaryLabel,
    VoidCallback? onSecondary,
  }) {
    HapticFeedback.mediumImpact();
    AppBottomSheet.show(
      context,
      builder: (ctx) => AppBottomSheet(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Text(
              title,
              style: AppType.section.copyWith(
                fontWeight: FontWeight.w900,
                color: AppColor.ink,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              explanation,
              style: AppType.body.copyWith(
                height: 1.5,
                color: AppColor.inkMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 24),
            TactilePrimaryButton(
              label: primaryLabel,
              onPressed: () {
                Navigator.of(ctx).pop();
                onPrimary();
              },
            ),
            if (secondaryLabel != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onSecondary?.call();
                },
                child: Text(
                  secondaryLabel,
                  style: AppType.bodyStrong.copyWith(
                    color: AppColor.inkMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _validateRecord(VehicleExpense expense) {
    final problems = const ReceiptWorkflowPolicy().coreIssues(expense);
    if (problems.isNotEmpty) throw FormatException(problems.join('. '));
  }

  Future<void> _saveAndCommitExpense() async {
    if (_linkedTripId != null && _eligibleTrip(_linkedTripId) == null) {
      AppToast.show(context, 'Unlink legacy trip first', isError: true);
      return;
    }
    if (_pickingReceipt || _isSaving) return;
    if (_dateNeedsReview) {
      AppToast.show(context, 'Choose purchase date', isError: true);
      await _pickDate();
      return;
    }
    final parsedAmount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim());
    if (parsedAmount == null || !parsedAmount.isFinite || parsedAmount <= 0) {
      HapticFeedback.heavyImpact();
      AppToast.show(context, 'Enter a valid amount', isError: true);
      return;
    }
    if (_confirmedByUser && _merchantController.text.trim().isEmpty) {
      AppToast.show(context, 'Enter merchant name', isError: true);
      return;
    }

    final vehicle =
        widget.appState.vehicles.where((v) => v.id == _vehicleId).firstOrNull;
    final vehicleName = vehicle != null
        ? (vehicle.make.isNotEmpty
            ? vehicle.make
            : vehicle.vehicleType.displayName.toLowerCase())
        : 'vehicle';
    final isCentsPerKm = vehicle?.taxMethod == TaxMethod.centsPerKm;
    final rateCents =
        widget.appState.taxRuleService.getRateCentsForDate(_selectedDate);

    final methodConflict = _preDbValidator.checkMethodConflict(
      isCentsPerKm: isCentsPerKm,
      category: _allocations.any((l) =>
              l.purpose == AllocationPurpose.work &&
              (l.category ?? _selectedCategory).isDirectlyDeductibleByDefault)
          ? ExpenseCategory.otherBusiness
          : _selectedCategory,
      rateCents: rateCents,
      vehicleName: vehicleName,
    );

    if (methodConflict != null && !_isVaultOnly) {
      _showTacticalGuidanceSheet(
        context: context,
        title: methodConflict.title,
        explanation: methodConflict.explanation,
        primaryLabel: methodConflict.primaryActionLabel,
        onPrimary: () {
          setState(() {
            _isVaultOnly = true;
            _vaultReason = 'cents_per_km_running_cost';
          });
          _commitSaveExpense(parsedAmount, true, 'cents_per_km_running_cost');
        },
        secondaryLabel: methodConflict.secondaryActionLabel,
        onSecondary: () {},
      );
      return;
    }

    final valResult = _evaluateValidation();
    if (valResult.isVaultOnlyRecommended && !_isVaultOnly) {
      final guidance = valResult.humanGuidance ??
          const HumanizedValidationError(
            title: 'Receipt from last tax year',
            explanation:
                'This purchase is dated before 1 July. We\'ll save the photo for your records so you have proof, without mixing it into this year\'s tax claim.',
            primaryActionLabel: 'Save Receipt',
            secondaryActionLabel: 'Change Date',
          );
      _showTacticalGuidanceSheet(
        context: context,
        title: guidance.title,
        explanation: guidance.explanation,
        primaryLabel: guidance.primaryActionLabel,
        onPrimary: () {
          setState(() {
            _isVaultOnly = true;
            _vaultReason = 'prior_tax_year';
          });
          _commitSaveExpense(parsedAmount, true, 'prior_tax_year');
        },
        secondaryLabel: guidance.secondaryActionLabel,
        onSecondary: _pickDate,
      );
      return;
    }

    await _commitSaveExpense(parsedAmount, _isVaultOnly, _vaultReason);
  }

  Future<void> _commitSaveExpense(
      double parsedAmount, bool isVault, String? reason) async {
    if (_isSaving) return;
    if (_linkedTripId != null && _eligibleTrip(_linkedTripId) == null) {
      AppToast.show(context, 'Unlink legacy trip first', isError: true);
      return;
    }
    if (_dateNeedsReview) {
      await _pickDate();
      return;
    }
    final gstText = _gstController.text.replaceAll(',', '').trim();
    final gst = double.tryParse(gstText);
    final error = _allocationError ??
        (_vehicleId == null
            ? 'Choose a vehicle before saving.'
            : (gstText.isNotEmpty &&
                    (gst == null ||
                        !gst.isFinite ||
                        gst < 0 ||
                        gst > parsedAmount / 11 + 0.01)
                ? 'Check the GST on the receipt, or leave it blank if unknown.'
                : null));
    if (error != null) {
      AppToast.show(context, error, isError: true);
      return;
    }
    if (reason == 'cents_per_km_running_cost' &&
        _allocations.any((line) =>
            line.purpose == AllocationPurpose.work &&
            (line.category ?? _selectedCategory)
                .isDirectlyDeductibleByDefault)) {
      isVault = false;
      reason = null;
    }
    final savedAllocations = List<ReceiptAllocation>.of(_allocations);
    final savedCategory = _selectedCategory;
    final savedDate = _selectedDate;
    final savedImagePath = _imagePath;
    final savedLinkedTripId = _linkedTripId;
    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    HapticFeedback.mediumImpact();

    try {
      final merchantName = _merchantController.text.trim().isNotEmpty
          ? _merchantController.text.trim()
          : 'Work Expense';

      final notesText = _notesController.text.trim();
      final finalNotes = notesText.isNotEmpty
          ? (notesText.contains(merchantName)
              ? notesText
              : '$notesText ($merchantName)')
          : merchantName;
      final auditTrail = await _receiptAuditService.create(
        merchant: merchantName,
        amount: parsedAmount,
        category: savedCategory,
        date: savedDate,
        currency: _currency,
        abn: _abnController.text.trim(),
        invoiceNumber: _invoiceController.text.trim(),
        gstAmount: gst,
        imageReplacementReviewed: _replacementReviewed,
        fieldValues: {
          "date": savedDate.toIso8601String(),
          "vehicleId": _vehicleId,
          "currency": _currency,
          "gstAmount": gst,
          "abn": _abnController.text.trim(),
          "invoiceNumber": _invoiceController.text.trim(),
          "allocations": savedAllocations.map((a) => a.toJson()).toList(),
        },
        imagePath: savedImagePath,
        ocrResult: widget.receiptOcrResult,
        existingAudit: widget.existingExpense?.receiptAudit,
        confirmedByUser: _confirmedByUser,
        detailsChanged: _detailsChanged,
      );
      if (!mounted) return;

      final parsedGst = gst;

      if (widget.existingExpense != null) {
        final updated = VehicleExpense(
          id: widget.existingExpense!.id,
          vehicleId: _vehicleId!,
          amount: parsedAmount,
          gstAmount: parsedGst,
          supplier: merchantName,
          currency: _currency,
          supplierAbn: _abnController.text.trim(),
          invoiceNumber: _invoiceController.text.trim(),
          allocations: savedAllocations,
          category: savedCategory,
          date: savedDate,
          receiptPath: savedImagePath,
          businessPercentage: widget.existingExpense!.businessPercentage,
          notes: finalNotes,
          linkedTripId: savedLinkedTripId,
          jobId: widget.existingExpense?.jobId,
          clientDedupId: widget.existingExpense!.clientDedupId,
          deletedAt: widget.existingExpense!.deletedAt,
          receiptAudit: auditTrail,
          isVaultOnly: isVault,
          vaultReason: reason,
          captureLatitude: widget.existingExpense!.captureLatitude,
          captureLongitude: widget.existingExpense!.captureLongitude,
        );
        if (widget.onSaveDraft == null) _validateRecord(updated);
        await (widget.onSaveDraft?.call(updated) ??
            widget.appState.saveWorkflowReceipt(updated));
      } else {
        final expense = VehicleExpense(
          id: 'exp_${DateTime.now().millisecondsSinceEpoch}',
          vehicleId: _vehicleId!,
          amount: parsedAmount,
          gstAmount: parsedGst,
          supplier: merchantName,
          currency: _currency,
          supplierAbn: _abnController.text.trim(),
          invoiceNumber: _invoiceController.text.trim(),
          allocations: savedAllocations,
          category: savedCategory,
          date: savedDate,
          receiptPath: savedImagePath,
          notes: finalNotes,
          linkedTripId: savedLinkedTripId,
          jobId: widget.existingExpense?.jobId,
          receiptAudit: auditTrail,
          isVaultOnly: isVault,
          vaultReason: reason,
          captureLatitude: _capturedLatitude,
          captureLongitude: _capturedLongitude,
        );
        if (widget.onSaveDraft == null) _validateRecord(expense);
        await (widget.onSaveDraft?.call(expense) ??
            widget.appState.saveWorkflowReceipt(expense));
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);

      AppToast.show(
        context,
        widget.onSaveDraft != null
            ? 'Draft updated'
            : isVault
                ? 'Receipt saved'
                : (auditTrail.needsReview
                    ? 'Saved for review'
                    : (auditTrail.reviewStatus == ReceiptReviewStatus.confirmed
                        ? 'Expense confirmed and saved'
                        : 'Expense saved')),
        isError: false,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.show(context, 'Could not save expense', isError: true);
    }
  }

  Widget _buildStatusPill({
    required Color backgroundColor,
    required Color textColor,
    required IconData icon,
    required String label,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(20),
        ),
        child: AdaptiveRow(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: textColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppType.navLabel.copyWith(
                color: textColor,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 3),
              Icon(Icons.chevron_right_rounded, size: 14, color: textColor),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showReceiptPhoto() async {
    final path = _imagePath;
    if (path == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Receipt photo'),
            leading: IconButton(
              tooltip: 'Close receipt photo',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Image.file(
                File(path),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) =>
                    const Text('Receipt preview unavailable'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatTripDayMonth(DateTime date) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    final dayName = days[date.weekday - 1];
    final monthName = months[date.month - 1];
    return '$dayName, ${date.day} $monthName';
  }

  String _formatTime(DateTime date) {
    final hour = date.hour;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = hour >= 12 ? 'PM' : 'AM';
    final formattedHour = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    return '$formattedHour:$minute $period';
  }

  String _categoryIdFor(ExpenseCategory category) {
    switch (category) {
      case ExpenseCategory.fuel:
        return 'Fuel';
      case ExpenseCategory.toolsMaterials:
        return 'Materials';
      case ExpenseCategory.maintenanceTyres:
        return 'Service';
      case ExpenseCategory.tollsParking:
        return 'Tolls';
      case ExpenseCategory.rego:
      case ExpenseCategory.insurance:
      case ExpenseCategory.interest:
      case ExpenseCategory.otherBusiness:
        return 'Other';
    }
  }

  ExpenseCategory _categoryFromId(String id) {
    switch (id) {
      case 'Fuel':
        return ExpenseCategory.fuel;
      case 'Materials':
      case 'Tools':
        return ExpenseCategory.toolsMaterials;
      case 'Service':
        return ExpenseCategory.maintenanceTyres;
      case 'Tolls':
        return ExpenseCategory.tollsParking;
      default:
        return ExpenseCategory.otherBusiness;
    }
  }

  Future<void> _showVehiclePickerSheet() async {
    final vehicles = widget.appState.vehicles;
    if (vehicles.isEmpty) return;
    await AppBottomSheet.show<void>(
      context,
      builder: (sheetCtx) => AppBottomSheet(
        showDragHandle: false,
        padding: EdgeInsets.zero,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Select vehicle', style: AppType.cardTitle),
              ),
              ...vehicles.map((v) => ListTile(
                    leading: const Icon(LucideIcons.truck, size: 18),
                    title: Text('${v.make} ${v.model}'),
                    subtitle: Text(v.regoPlate),
                    trailing: v.id == _vehicleId
                        ? const Icon(LucideIcons.check,
                            color: AppColor.brand, size: 18)
                        : null,
                    onTap: () {
                      setState(() {
                        _vehicleId = v.id;
                        _linkedTripId = null;
                        _suggestedTripId = null;
                        _confirmedByUser = false;
                        _detailsChanged = true;
                      });
                      Navigator.of(sheetCtx).pop();
                    },
                  )),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAllocationSheet() async {
    await AppBottomSheet.show<void>(
      context,
      builder: (sheetCtx) => AppBottomSheet(
        showDragHandle: false,
        padding: EdgeInsets.zero,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 16,
            ),
            child: ValueListenableBuilder<int>(
              valueListenable: _allocationSheetTick,
              builder: (_, __, ___) =>
                  SingleChildScrollView(child: _buildAllocationEditor()),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteExpense() async {
    final existing = widget.existingExpense;
    if (existing == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete expense?'),
        content: const Text(
          'This expense and its receipt record will be removed from your vault.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColor.critical),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      widget.appState.deleteExpense(existing.id);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vehicle =
        widget.appState.vehicles.where((v) => v.id == _vehicleId).firstOrNull;
    final vehicleName = vehicle != null
        ? (vehicle.make.isNotEmpty
            ? '${vehicle.make} ${vehicle.model} · ${vehicle.regoPlate}'
            : vehicle.vehicleType.displayName)
        : 'Select vehicle';
    final isCentsPerKm = vehicle?.taxMethod == TaxMethod.centsPerKm;
    final rateCents =
        widget.appState.taxRuleService.getRateCentsForDate(_selectedDate);

    final methodConflict = _preDbValidator.checkMethodConflict(
      isCentsPerKm: isCentsPerKm,
      category: _allocations.any((l) =>
              l.purpose == AllocationPurpose.work &&
              (l.category ?? _selectedCategory).isDirectlyDeductibleByDefault)
          ? ExpenseCategory.otherBusiness
          : _selectedCategory,
      rateCents: rateCents,
      vehicleName: vehicleName,
    );
    final valResult = _evaluateValidation();
    final parsedAmount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
            0.0;
    final parsedGst =
        double.tryParse(_gstController.text.replaceAll(',', '').trim());
    final legalMaxGst = parsedAmount > 0
        ? double.parse((parsedAmount / 11.0).toStringAsFixed(2))
        : 0.0;
    final isGstExceeded = parsedGst != null && parsedGst > (legalMaxGst + 0.05);

    final bool isAtoReady =
        valResult.atoReport.isAuditReady && !_dateNeedsReview && !isGstExceeded;
    final bool abnNeedsReview = _abnController.text.trim().isEmpty;
    final bool invoiceNeedsReview = _invoiceController.text.trim().isEmpty;

    final linkedTrip =
        _linkedTripId != null ? _eligibleTrip(_linkedTripId) : null;
    final String? linkedTripLabel = _linkedTripId != null
        ? (linkedTrip != null
            ? '${_formatTripDayMonth(linkedTrip.date)} at ${_formatTime(linkedTrip.date)} · ${linkedTrip.distanceKm.toStringAsFixed(1)} km'
            : 'Legacy link — unlink or review')
        : null;

    final String primaryCtaLabel = widget.onSaveDraft != null
        ? 'Update Receipt Draft'
        : widget.existingExpense != null
            ? 'Save Changes'
            : 'Save';

    return Scaffold(
      backgroundColor: AppColor.canvas,
      appBar: AppBar(
        backgroundColor: AppColor.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              size: 18, color: AppColor.ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Expense detail',
          style: AppType.section
              .copyWith(fontWeight: FontWeight.w900, color: AppColor.ink),
        ),
        centerTitle: true,
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(LucideIcons.ellipsisVertical,
                size: 20, color: AppColor.ink),
            onSelected: (value) {
              if (value == 'vault_only') {
                setState(() {
                  _isVaultOnly = !_isVaultOnly;
                  _vaultReason = _isVaultOnly ? 'user_marked_vault_only' : null;
                  _detailsChanged = true;
                });
              } else if (value == 'delete') {
                _confirmDeleteExpense();
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem<String>(
                value: 'vault_only',
                child: Row(
                  children: [
                    Icon(
                      _isVaultOnly
                          ? LucideIcons.checkSquare
                          : LucideIcons.archive,
                      size: 16,
                      color: AppColor.ink,
                    ),
                    const SizedBox(width: 10),
                    Text(_isVaultOnly
                        ? 'Include in tax claim'
                        : 'Save to Vault only'),
                  ],
                ),
              ),
              if (widget.existingExpense != null)
                const PopupMenuItem<String>(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(LucideIcons.trash2,
                          size: 16, color: AppColor.critical),
                      SizedBox(width: 10),
                      Text('Delete',
                          style: TextStyle(color: AppColor.critical)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _isSaving,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Zone 1: Evidence Header
              ExpenseEvidenceHeader(
                receiptImagePath: _imagePath,
                isAtoReady: isAtoReady,
                statusLabel: _isVaultOnly
                    ? 'Vault Only'
                    : (isAtoReady ? 'ATO Ready' : 'Needs Review'),
                onTapThumbnail: (_imagePath != null &&
                        _imagePath!.trim().isNotEmpty)
                    ? _showReceiptPhoto
                    : null,
                onRetakeReceipt:
                    _pickingReceipt || _isSaving ? null : _attachReceipt,
              ),
              const SizedBox(height: 16),

              // Zone 2: Core Form
              ExpenseCoreForm(
                amountController: _amountController,
                gstController: _gstController,
                merchantController: _merchantController,
                dateText: _dateNeedsReview
                    ? 'Choose purchase date'
                    : Formatters.date(_selectedDate),
                onTapDate: _pickDate,
                selectedCategory: _categoryIdFor(_selectedCategory),
                onCategorySelected: (id) {
                  setState(() {
                    _selectedCategory = _categoryFromId(id);
                    _refreshTripSuggestion();
                    _categoryConfirmed = true;
                    _detailsChanged = true;
                  });
                },
                linkedTripLabel: linkedTripLabel,
                onTapLinkedTrip: _showTripSelectorSheet,
                onClearLinkedTrip: _linkedTripId != null
                    ? () => setState(() {
                          _linkedTripId = null;
                          _autoMatchReason = null;
                          _detailsChanged = true;
                        })
                    : null,
                highlightAmount: parsedAmount <= 0,
                highlightGst: isGstExceeded,
                highlightMerchant: _merchantController.text.trim().isEmpty,
                highlightDate: _dateNeedsReview,
                highlightCategory: !_categoryConfirmed,
                onAmountChanged: (_) => setState(() => _detailsChanged = true),
                onGstChanged: (_) => setState(() => _detailsChanged = true),
                onMerchantChanged: (_) =>
                    setState(() => _detailsChanged = true),
              ),
              if (methodConflict != null) ...[
                const SizedBox(height: 12),
                _buildStatusPill(
                  backgroundColor: AppColor.attentionTint,
                  textColor: AppColor.attentionStrong,
                  icon: LucideIcons.alertCircle,
                  label: methodConflict.title,
                  onTap: () => _showTacticalGuidanceSheet(
                    context: context,
                    title: methodConflict.title,
                    explanation: methodConflict.explanation,
                    primaryLabel: methodConflict.primaryActionLabel,
                    onPrimary: () {
                      setState(() {
                        _isVaultOnly = true;
                        _vaultReason = 'cents_per_km_running_cost';
                      });
                      _commitSaveExpense(
                          parsedAmount, true, 'cents_per_km_running_cost');
                    },
                    secondaryLabel: methodConflict.secondaryActionLabel,
                    onSecondary: () {},
                  ),
                ),
              ],
              if (_suggestedTripId != null) ...[
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  child: CheckboxListTile(
                    key: const ValueKey('accept-suggested-trip'),
                    value: false,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Suggested trip link'),
                    subtitle: Text(
                      '${_autoMatchReason ?? 'A nearby trip may match this receipt.'}\nLinking a trip does not confirm business use.',
                    ),
                    onChanged: (accepted) {
                      if (accepted != true) return;
                      if (_eligibleTrip(_suggestedTripId) == null) {
                        setState(_refreshTripSuggestion);
                        return;
                      }
                      setState(() {
                        _linkedTripId = _suggestedTripId;
                        _suggestedTripId = null;
                        _confirmedByUser = false;
                        _detailsChanged = true;
                      });
                      _allocationSheetTick.value++;
                    },
                  ),
                ),
              ],
              const SizedBox(height: 16),

              // Zone 3: Collapsible Tax & Audit Details
              ExpenseTaxDetailsSection(
                initiallyExpanded: abnNeedsReview || invoiceNeedsReview,
                abnController: _abnController,
                invoiceNumberController: _invoiceController,
                notesController: _notesController,
                selectedVehicleLabel: vehicleName,
                onTapVehicle: _showVehiclePickerSheet,
                allocationLabel: _allocations.isEmpty
                    ? '100% Business'
                    : '${_allocations.length} split(s)',
                onTapAllocation: _showAllocationSheet,
                highlightAbn: abnNeedsReview,
                highlightInvoiceNumber: invoiceNeedsReview,
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                key: const ValueKey('confirm-expense-details'),
                value: _confirmedByUser,
                onChanged: _isSaving || _pickingReceipt
                    ? null
                    : (value) =>
                        setState(() => _confirmedByUser = value ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                    'I checked the amount, date, category and receipt'),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: TactilePrimaryButton(
            label: primaryCtaLabel,
            baseColor: AppColor.brand,
            isLoading: _isSaving,
            onPressed:
                _isSaving || _pickingReceipt ? null : _saveAndCommitExpense,
          ),
        ),
      ),
    );
  }

  void _showTripSelectorSheet() {
    final candidateTrips = widget.appState.trips.where(_isEligibleTrip).toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    AppBottomSheet.show(
      context,
      builder: (ctx) => AppBottomSheet(
        showDragHandle: false,
        padding: EdgeInsets.zero,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (layoutCtx, constraints) => ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight.isFinite
                    ? constraints.maxHeight * 0.75
                    : 560,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: AdaptiveRow(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'LINK TO WORK TRIP',
                          style: AppType.eyebrow.copyWith(
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              size: 20, color: AppColor.inkMuted),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                  ),
                  if (_linkedTripId != null) ...[
                    ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColor.critical.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(LucideIcons.unlink,
                            color: AppColor.critical, size: 18),
                      ),
                      title: Text(
                        'Unlink current trip',
                        style: AppType.bodyStrong.copyWith(
                          color: AppColor.critical,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        'Remove evidence correlation with this trip',
                        style: AppType.navLabel
                            .copyWith(fontWeight: FontWeight.w400),
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _linkedTripId = null;
                          _autoMatchReason = null;
                        });
                        Navigator.of(ctx).pop();
                      },
                    ),
                    const Divider(height: 1, color: AppColor.line),
                  ],
                  Expanded(
                    child: candidateTrips.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                'No eligible trips for this receipt’s vehicle, financial year and category.',
                                textAlign: TextAlign.center,
                                style: AppType.secondary.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            itemCount: candidateTrips.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1, color: AppColor.line),
                            itemBuilder: (context, index) {
                              final trip = candidateTrips[index];
                              final isSelected = trip.id == _linkedTripId;
                              final dateStr =
                                  '${trip.date.day}/${trip.date.month}/${trip.date.year}';
                              final timeStr =
                                  '${trip.date.hour.toString().padLeft(2, '0')}:${trip.date.minute.toString().padLeft(2, '0')}';

                              return ListTile(
                                selected: isSelected,
                                selectedTileColor:
                                    AppColor.surfaceNavy.withValues(alpha: 0.08),
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? AppColor.surfaceNavy
                                            .withValues(alpha: 0.2)
                                        : AppColor.canvas,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    LucideIcons.car,
                                    color: isSelected
                                        ? AppColor.surfaceNavy
                                        : AppColor.inkMuted,
                                    size: 18,
                                  ),
                                ),
                                title: Text(
                                  '$dateStr ($timeStr) • ${trip.distanceKm.toStringAsFixed(1)} km',
                                  style: AppType.secondary.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: isSelected
                                        ? AppColor.surfaceNavy
                                        : AppColor.ink,
                                  ),
                                ),
                                subtitle: Text(
                                  trip.purpose.isNotEmpty
                                      ? trip.purpose
                                      : (trip.classification ==
                                              TripClassification.business
                                          ? 'Business Drive'
                                          : 'Personal Drive'),
                                  style: AppType.navLabel.copyWith(
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                                trailing: isSelected
                                    ? const Icon(LucideIcons.check,
                                        color: AppColor.surfaceNavy, size: 20)
                                    : const Icon(Icons.chevron_right_rounded,
                                        color: AppColor.inkMuted, size: 18),
                                onTap: () {
                                  if (!_isEligibleTrip(trip)) return;
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _suggestedTripId = null;
                                    _confirmedByUser = false;
                                    _detailsChanged = true;
                                    _linkedTripId = trip.id;
                                    _autoMatchReason =
                                        'Manual selection: Trip on $dateStr ($timeStr)';
                                  });
                                  Navigator.of(ctx).pop();
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

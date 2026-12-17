import 'receipt_capture_coordinator.dart';
import '../../widgets/adaptive_row.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:kiloclaim/ui/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/trip.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_expense.dart';
import '../../../services/evidence/evidence_auto_match_engine.dart';
import '../../../services/ocr/australian_business_register_service.dart';
import '../../../services/ocr/receipt_audit_service.dart';
import '../../../services/ocr/receipt_intelligence_service.dart';
import '../../../services/ocr/receipt_pre_db_validator.dart';
import '../../../services/receipts/receipt_document_integrity.dart';
import '../../../services/receipts/receipt_workflow_policy.dart';
import '../../../services/scanner/document_scanner_service.dart';
import '../../../services/tax/ato_tax_period_engine.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/layout/adaptive_action_page.dart';
import '../../widgets/tactile_primary_button.dart';
import 'widgets/ato_substantiation_card.dart';
import 'widgets/expense_core_form.dart';
import 'widgets/expense_tax_details_section.dart';
import 'widgets/receipt_pinned_viewer.dart';
import 'widgets/receipt_split_sheet.dart';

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
  final Future<ReceiptOcrResult?>? asyncOcrFuture;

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
    this.asyncOcrFuture,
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
  late final TextEditingController _itemController;
  DateTime? _issueDate;
  String? _currency;
  bool _replacementReviewed = false;
  late ExpenseCategory _selectedCategory;
  late DateTime _selectedDate;
  List<ReceiptAllocation> _allocations = [];
  String? _vehicleId;
  bool _categoryConfirmed = false;
  bool _dateConfirmed = false;
  bool _isSaving = false;
  bool _saveAttempted = false;
  bool _duplicate = false;
  Timer? _duplicateTimer;
  (bool, bool, bool) _lastWarnings = (false, false, false);

  double get _amount =>
      double.tryParse(_amountController.text.replaceAll(',', '').trim()) ?? 0;

  (bool, bool, bool) get _warnings {
    if (!_saveAttempted) return (false, false, false);
    final total = _amount;
    final gstText = _gstController.text.replaceAll(',', '').trim();
    final gst = double.tryParse(gstText);
    return (
      !total.isFinite || total <= 0,
      _merchantController.text.trim().isEmpty,
      gstText.isNotEmpty &&
          (gst == null || !gst.isFinite || gst < 0 || gst > total / 11 + 0.01)
    );
  }

  bool _checkDuplicate() {
    if (_dateNeedsReview ||
        _merchantController.text.trim().isEmpty ||
        _amount <= 0) {
      return false;
    }
    return _evaluateValidation().isDuplicateSuspected;
  }

  void _scheduleDuplicateCheck() {
    _duplicateTimer?.cancel();
    _duplicateTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || _isSaving) return;
      final duplicate = _checkDuplicate();
      if (duplicate != _duplicate) setState(() => _duplicate = duplicate);
    });
  }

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
  final AustralianBusinessRegisterService _abrService =
      const AustralianBusinessRegisterService();
  AbrEntityRecord? _abrRecord;
  bool _isAbrLookupPending = false;
  bool _isAsyncOcrRunning = false;
  int _ocrRequest = 0;
  final _editedFields = <TextEditingController>{};
  bool _applyingAsyncOcr = false;
  ReceiptOcrResult? _resolvedOcrResult;
  Timer? _abrDebounce;

  @override
  void initState() {
    super.initState();
    _capturedLatitude = widget.existingExpense?.captureLatitude;
    _capturedLongitude = widget.existingExpense?.captureLongitude;
    _vehicleId =
        widget.existingExpense?.vehicleId ?? widget.appState.primaryVehicle?.id;
    _allocations = List.of(widget.existingExpense?.allocations ?? []);
    _merchantController = TextEditingController(
        text: widget.merchant.isNotEmpty
            ? widget.merchant
            : widget.existingExpense?.supplier ?? '');
    final amount = widget.amount > 0
        ? widget.amount
        : widget.existingExpense?.amount ?? 0.0;
    _amountController = TextEditingController(
      text: amount > 0 ? amount.toStringAsFixed(2) : '',
    );
    final initialGst =
        widget.existingExpense?.gstAmount ?? widget.receiptOcrResult?.gstAmount;
    _gstController = TextEditingController(
      text: initialGst != null ? initialGst.toStringAsFixed(2) : '',
    );
    final fields = widget.existingExpense?.receiptAudit?.currentFields;
    _itemController = TextEditingController(
        text: fields?['itemDescription']?.toString() ?? '');
    _issueDate = DateTime.tryParse(fields?['issueDate']?.toString() ?? '');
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
    _selectedCategory = widget.existingExpense?.category ??
        widget.receiptOcrResult?.category ??
        _resolveInitialCategory();
    if (widget.existingExpense == null) {
      final matchedRule = widget.appState.matchSupplierRule(
        supplierAbn: _abnController.text.trim(),
        supplierName: _merchantController.text.trim(),
      );
      if (matchedRule != null) {
        _selectedCategory = matchedRule.defaultCategory;
      }
    }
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

    // Controller notifications also fire on selection and focus changes.
    // Only edits to the text invalidate a review.
    for (final field in [
      _amountController,
      _gstController,
      _merchantController,
      _notesController,
      _itemController,
      _abnController,
      _invoiceController
    ]) {
      var previous = field.text;
      field.addListener(() {
        if (!mounted || previous == field.text) return;
        previous = field.text;
        if (_applyingAsyncOcr) return;
        _editedFields.add(field);
        _detailsChanged = true;
        if (field == _abnController) _scheduleAbrLookup();
        final affectsDuplicate =
            field == _amountController || field == _merchantController;
        if (affectsDuplicate) _scheduleDuplicateCheck();
        final warnings = _warnings;
        if (_confirmedByUser ||
            warnings != _lastWarnings ||
            (affectsDuplicate && _duplicate)) {
          setState(() {
            _confirmedByUser = false;
            _lastWarnings = warnings;
            if (affectsDuplicate) _duplicate = false;
          });
        }
      });
    }
    if (widget.asyncOcrFuture != null) {
      _isAsyncOcrRunning = true;
      unawaited(_attachAsyncOcr(widget.asyncOcrFuture!));
    }
    _duplicate = _checkDuplicate();
    _checkAutoTripSuggestion();
    _scheduleAbrLookup(immediate: true);
    if (widget.existingExpense == null) {
      unawaited(_captureCurrentLocation());
    }
  }

  List<String> get _pagePaths {
    if (_replacementReviewed) {
      final single = _imagePath?.trim();
      if (single != null && single.isNotEmpty) return [single];
      return const [];
    }
    final raw =
        widget.existingExpense?.receiptAudit?.currentFields['pagePaths'];
    if (raw is List) {
      final list =
          raw.whereType<String>().where((p) => p.trim().isNotEmpty).toList();
      if (list.isNotEmpty) return list;
    }
    final single = _imagePath?.trim();
    if (single != null && single.isNotEmpty) return [single];
    return const [];
  }

  void _scheduleAbrLookup({bool immediate = false}) {
    _abrDebounce?.cancel();
    final digits = _abnController.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 11) {
      if (_abrRecord != null || _isAbrLookupPending) {
        setState(() {
          _abrRecord = null;
          _isAbrLookupPending = false;
        });
      }
      return;
    }
    if (immediate) {
      unawaited(_runAbrLookup(digits));
      return;
    }
    _abrDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) unawaited(_runAbrLookup(digits));
    });
  }

  Future<void> _runAbrLookup(String abnDigits) async {
    if (!mounted) return;
    setState(() => _isAbrLookupPending = true);
    final record = await _abrService.lookupAbn(rawAbn: abnDigits);
    if (!mounted) return;
    final currentDigits = _abnController.text.replaceAll(RegExp(r'\D'), '');
    if (currentDigits != abnDigits) return;
    setState(() {
      _abrRecord = record;
      _isAbrLookupPending = false;
    });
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
    if (_selectedCategory.isCarExpense || _vehicleId == null) return;
    if (_linkedTripId == null && _suggestedTripId == null) {
      final period = const AtoTaxPeriodEngine().forDate(_selectedDate);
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
        // The match engine already filters vehicle, classification and time.
        candidateTrips: widget.appState.trips
            .where((trip) => period.containsExpenseDate(trip.date))
            .toList(),
        receiptLatitude: tempExpense.captureLatitude,
        receiptLongitude: tempExpense.captureLongitude,
      );
      if (match != null && match.confidenceScore >= 0.80) {
        _suggestedTripId = match.trip.id;
        _autoMatchReason = match.matchReason;
      }
    }
  }

  ExpenseCategory _resolveInitialCategory() {
    final source =
        '${widget.categoryName}\n${widget.merchant}\n${widget.existingExpense?.notes ?? ''}';
    final match = _receiptIntelligence.classify(source);
    return match.category;
  }

  Future<void> _attachAsyncOcr(Future<ReceiptOcrResult?> future) async {
    final request = ++_ocrRequest;
    final expectedImagePath = _imagePath;
    try {
      final ocr = await future;
      if (!mounted ||
          request != _ocrRequest ||
          ocr == null ||
          _isSaving ||
          _imagePath != expectedImagePath) {
        return;
      }
      setState(() {
        _confirmedByUser = false;
        _resolvedOcrResult = ocr;
        _applyingAsyncOcr = true;
        try {
          if (!_editedFields.contains(_merchantController) &&
              _merchantController.text.trim().isEmpty &&
              ocr.merchant.trim().isNotEmpty) {
            _merchantController.text = ocr.merchant;
          }
          if (!_editedFields.contains(_amountController) &&
              _amountController.text.trim().isEmpty &&
              ocr.amount > 0) {
            _amountController.text = ocr.amount.toStringAsFixed(2);
          }
          if (!_editedFields.contains(_gstController) &&
              _gstController.text.trim().isEmpty &&
              ocr.gstAmount != null &&
              ocr.gstAmount! > 0) {
            _gstController.text = ocr.gstAmount!.toStringAsFixed(2);
          }
          if (!_editedFields.contains(_abnController) &&
              _abnController.text.trim().isEmpty &&
              (ocr.abn?.trim().isNotEmpty ?? false)) {
            _abnController.text = ocr.abn!.trim();
          }
          if (!_editedFields.contains(_invoiceController) &&
              _invoiceController.text.trim().isEmpty &&
              (ocr.invoiceNumber?.trim().isNotEmpty ?? false)) {
            _invoiceController.text = ocr.invoiceNumber!.trim();
          }
        } finally {
          _applyingAsyncOcr = false;
        }
        if (!_editedFields.contains(_amountController) &&
            ocr.currency != null &&
            ocr.currency!.trim().isNotEmpty) {
          _currency = ocr.currency;
        }
        if (!_dateConfirmed) {
          if (ocr.parsedDate != null) {
            _selectedDate = ocr.parsedDate!;
          }
          _dateNeedsReview = ocr.dateNeedsReview;
        }
        if (!_categoryConfirmed) {
          _selectedCategory = ocr.category;
        }
        _lastWarnings = _warnings;
        _duplicate = _checkDuplicate();
        _refreshTripSuggestion();
      });
      _scheduleAbrLookup(immediate: true);
    } catch (e) {
      debugPrint('[ExpenseDetailScreen] Async OCR failed: $e');
    } finally {
      if (mounted &&
          request == _ocrRequest &&
          _imagePath == expectedImagePath) {
        setState(() => _isAsyncOcrRunning = false);
      }
    }
  }

  @override
  void dispose() {
    _abrDebounce?.cancel();
    _duplicateTimer?.cancel();
    _merchantController.dispose();
    _amountController.dispose();
    _gstController.dispose();
    _itemController.dispose();
    _notesController.dispose();
    _abnController.dispose();
    _invoiceController.dispose();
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
              onPrimary: AppColor.surface,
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
        _dateConfirmed = true;
        _duplicate = _checkDuplicate();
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
        _isAsyncOcrRunning = widget.existingExpense == null;
        if (_isAsyncOcrRunning && !_dateConfirmed) _dateNeedsReview = true;
        _imagePath = path;
        _resolvedOcrResult = null;
        _replacementReviewed = true;
        _confirmedByUser = false;
        _detailsChanged = true;
      });
      if (_isAsyncOcrRunning) {
        unawaited(_attachAsyncOcr(ReceiptCaptureCoordinator.runSingleShotOcr(
            context: context,
            appState: widget.appState,
            imagePath: path,
            canShowBanner: () => mounted && _imagePath == path)));
      }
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

  ReceiptOcrResult? get _activeOcrResult =>
      _resolvedOcrResult ??
      (_replacementReviewed ? null : widget.receiptOcrResult);

  ReceiptValidationResult _evaluateValidation({bool checkDuplicates = true}) {
    final amt =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
            0.0;
    final gst = double.tryParse(_gstController.text.replaceAll(',', '').trim());
    final activeOcr = _activeOcrResult;
    final rawText = activeOcr?.rawText ??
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
      lineObservations: activeOcr?.lineObservations ?? const [],
      category: _selectedCategory,
      confidence: activeOcr?.confidence ?? 0.9,
      evidence: activeOcr?.evidence ?? const [],
      rawText: rawText,
    );
    final existingReceipts = !checkDuplicates
        ? const <ReceiptFingerprint>[]
        : widget.appState.expenses
            .where((e) =>
                !e.isDeleted &&
                e.id != widget.existingExpense?.id &&
                DateUtils.isSameDay(e.date, _selectedDate))
            .map((e) => ReceiptFingerprint(
                  merchant: e.supplier ?? '',
                  amount: e.amount,
                  date: e.date,
                ))
            .toList(growable: false);
    return _preDbValidator.validateAndSanitize(
      ocrResult: ocr,
      abrRecord: _abrRecord,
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
    if (!_saveAttempted) {
      setState(() {
        _saveAttempted = true;
        _lastWarnings = _warnings;
      });
    }
    if (_linkedTripId != null && _eligibleTrip(_linkedTripId) == null) {
      AppToast.show(context, 'Remove the existing trip link first',
          isError: true);
      return;
    }
    if (_pickingReceipt || _isSaving) return;
    if (_dateNeedsReview) {
      AppToast.show(context, 'Choose purchase date', isError: true);
      await _pickDate();
      return;
    }
    final parsedAmount = _amount;
    if (!parsedAmount.isFinite || parsedAmount <= 0) {
      HapticFeedback.heavyImpact();
      AppToast.show(context, 'Enter a valid amount', isError: true);
      return;
    }
    if (_confirmedByUser && _merchantController.text.trim().isEmpty) {
      AppToast.show(context, 'Enter the business you paid', isError: true);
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

    final valResult = _evaluateValidation(checkDuplicates: false);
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
      AppToast.show(context, 'Remove the existing trip link first',
          isError: true);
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

      final finalNotes = _notesController.text.trim();
      List<String>? replacementHashes;
      if (_replacementReviewed &&
          savedImagePath != null &&
          savedImagePath.trim().isNotEmpty &&
          File(savedImagePath).existsSync()) {
        replacementHashes =
            await ReceiptDocumentIntegrity.inspect([savedImagePath]);
      }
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
          "itemDescription": _itemController.text.trim(),
          "issueDate": _issueDate?.toIso8601String(),
          "vehicleId": _vehicleId,
          "currency": _currency,
          "gstAmount": gst,
          "abn": _abnController.text.trim(),
          "invoiceNumber": _invoiceController.text.trim(),
          "allocations": savedAllocations.map((a) => a.toJson()).toList(),
          if (_replacementReviewed && savedImagePath != null)
            "pagePaths": [savedImagePath],
          if (replacementHashes != null) "pageHashes": replacementHashes,
        },
        imagePath: savedImagePath,
        ocrResult: _activeOcrResult,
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
          id: 'exp_${DateTime.now().microsecondsSinceEpoch}',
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

      if (widget.onSaveDraft == null &&
          (_confirmedByUser || _detailsChanged) &&
          merchantName != 'Work Expense') {
        await widget.appState.saveSupplierRuleOverride(
          supplierAbn: _abnController.text.trim().isEmpty
              ? null
              : _abnController.text.trim(),
          supplierName: merchantName,
          category: savedCategory,
          scope: savedCategory.isCarExpense
              ? ExpenseScope.vehicle
              : ExpenseScope.business,
        );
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
    final pill = Container(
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
    );
    if (onTap == null) return pill;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Center(
          widthFactor: 1.0,
          child: pill,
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
                cacheWidth: 960,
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
                        if (v.id == _vehicleId) return;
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
    final totalReceiptAmount =
        double.tryParse(_amountController.text.replaceAll(',', '').trim()) ??
            0.0;
    final receiptGst =
        double.tryParse(_gstController.text.replaceAll(',', '').trim());
    final updated = await ReceiptSplitSheet.show(
      context,
      totalReceiptAmount: totalReceiptAmount,
      receiptGstAmount: receiptGst,
      defaultCategory: _selectedCategory,
      initialAllocations: _allocations,
      readOnly: _isSaving,
      onChanged: (next) {
        if (!mounted) return;
        setState(() {
          _allocations = List<ReceiptAllocation>.of(next);
          _confirmedByUser = false;
          _detailsChanged = true;
        });
      },
    );
    if (updated != null && mounted) {
      setState(() {
        _allocations = List<ReceiptAllocation>.of(updated);
        _confirmedByUser = false;
        _detailsChanged = true;
      });
    }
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
      try {
        await widget.appState.deleteExpenseChecked(existing.id);
        if (mounted) Navigator.of(context).pop();
      } catch (_) {
        if (mounted) {
          AppToast.show(context, 'Could not delete receipt', isError: true);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vehicle =
        widget.appState.vehicles.where((v) => v.id == _vehicleId).firstOrNull;
    final vehicleName = vehicle == null
        ? 'Select vehicle'
        : vehicle.make.isNotEmpty
            ? vehicle.displayName
            : vehicle.vehicleType.displayName;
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
    final (invalidAmount, missingMerchant, isGstExceeded) = _lastWarnings;
    final extractedFromReceipt = _activeOcrResult != null;
    final linkedTrip =
        _linkedTripId != null ? _eligibleTrip(_linkedTripId) : null;
    final String? linkedTripLabel = _linkedTripId != null
        ? (linkedTrip != null
            ? '${_formatTripDayMonth(linkedTrip.date)} at ${_formatTime(linkedTrip.date)} · ${linkedTrip.distanceKm.toStringAsFixed(1)} km'
            : 'Legacy link — unlink or review')
        : null;

    final extracted = widget.existingExpense == null && extractedFromReceipt;
    final editingReceipt = widget.existingExpense != null &&
        (_imagePath?.trim().isNotEmpty ?? false) &&
        widget.onSaveDraft == null;
    final String primaryCtaLabel = widget.onSaveDraft != null
        ? 'Update Receipt Draft'
        : widget.existingExpense != null
            ? 'Save Changes'
            : 'Save';

    return AdaptiveActionPage(
      centerWhenFits: false,
      backgroundColor: AppColor.canvas,
      appBar: AppBar(
        backgroundColor: AppColor.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              size: 18, color: AppColor.ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          extracted
              ? 'Review your receipt'
              : editingReceipt
                  ? 'Edit receipt details'
                  : 'Expense detail',
          style: AppType.section,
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
      bodyBuilder: (context, budget) => AbsorbPointer(
        absorbing: _isSaving,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(S.lg, S.lg, S.lg, S.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (extracted || editingReceipt) ...[
                Text(
                    extracted
                        ? 'Draft extracted from photo, not saved. Check the merchant, date, amount and category.'
                        : 'Check the receipt before updating this record.',
                    key: const ValueKey('receipt-review-guidance'),
                    style: AppType.secondary),
                const SizedBox(height: S.md),
              ],
              if (_isAsyncOcrRunning) ...[
                const Text('Reading receipt…', style: AppType.secondary),
                const LinearProgressIndicator(),
                const SizedBox(height: S.sm)
              ],
              if (_duplicate) ...[
                const SizedBox(height: S.sm),
                _buildStatusPill(
                  backgroundColor: AppColor.attentionTint,
                  textColor: AppColor.attentionStrong,
                  icon: LucideIcons.alertTriangle,
                  label: 'Possible duplicate receipt',
                  onTap: () => _showTacticalGuidanceSheet(
                    context: context,
                    title: 'Possible duplicate receipt',
                    explanation:
                        'A receipt with the same supplier, amount, and date is already recorded. Review both before saving separately.',
                    primaryLabel: 'Keep Reviewing',
                    onPrimary: () {},
                  ),
                ),
              ],
              ExpenseCoreForm(
                attachment: _pagePaths.isEmpty
                    ? _ScanStrip(
                        onTap: _pickingReceipt || _isSaving
                            ? null
                            : _attachReceipt)
                    : ReceiptPinnedViewer(
                        receiptPath: _imagePath,
                        pagePaths: _pagePaths,
                        onFullScreenZoom: (_imagePath != null &&
                                _imagePath!.trim().isNotEmpty)
                            ? _showReceiptPhoto
                            : null,
                        onReplacePhoto: _pickingReceipt || _isSaving
                            ? null
                            : _attachReceipt,
                      ),
                amountController: _amountController,
                merchantController: _merchantController,
                dateText: _dateNeedsReview
                    ? 'Choose purchase date'
                    : Formatters.date(_selectedDate),
                onTapDate: _pickDate,
                selectedCategory: _selectedCategory,
                currency: _currency,
                onCategorySelected: (category) {
                  setState(() {
                    _selectedCategory = category;
                    _confirmedByUser = false;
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
                          _confirmedByUser = false;
                          _detailsChanged = true;
                          _autoMatchReason = null;
                        })
                    : null,
                highlightAmount: invalidAmount,
                highlightMerchant: missingMerchant,
                dateNeedsReview: _dateNeedsReview,
                highlightDate: _saveAttempted && _dateNeedsReview,
              ),
              if (isGstExceeded)
                Padding(
                    padding: const EdgeInsets.only(top: S.sm),
                    child: Text(
                        'Check the GST on the receipt, or leave it blank if unknown.',
                        style: AppType.secondary
                            .copyWith(color: AppColor.attentionInk))),
              const SizedBox(height: S.md),
              ExpenseWorkDetails(
                  vehicle: vehicleName,
                  onTapVehicle: _showVehiclePickerSheet,
                  notes: _notesController,
                  item: _itemController,
                  purchaseDate: _selectedDate,
                  issueDate: _issueDate,
                  onIssueChanged: (date) {
                    setState(() {
                      _issueDate = date;
                      _detailsChanged = true;
                      _confirmedByUser = false;
                    });
                  },
                  onSplit: _showAllocationSheet,
                  allocations: _allocations),
              if (methodConflict != null &&
                  !_isVaultOnly &&
                  (_saveAttempted ||
                      extractedFromReceipt ||
                      widget.existingExpense != null)) ...[
                const SizedBox(height: S.md),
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
                      _saveAndCommitExpense();
                    },
                    secondaryLabel: methodConflict.secondaryActionLabel,
                    onSecondary: () {},
                  ),
                ),
              ],
              if (_suggestedTripId != null) ...[
                const SizedBox(height: S.md),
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
                    },
                  ),
                ),
              ],
              const SizedBox(height: S.sm),
              ExpenseTaxDetailsSection(
                  gstController: _gstController,
                  highlightGst: isGstExceeded,
                  abnController: _abnController,
                  invoiceNumberController: _invoiceController,
                  supplierStatus: SupplierStatus(
                      abrRecord: _abrRecord,
                      isAbrLookupPending: _isAbrLookupPending)),
            ],
          ),
        ),
      ),
      bottomAction: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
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
          ),
          const SizedBox(height: S.sm),
          TactilePrimaryButton(
            label: primaryCtaLabel,
            leadingIcon: Icons.check_rounded,
            baseColor: AppColor.brand,
            isLoading: _isSaving,
            onPressed:
                _isSaving || _pickingReceipt ? null : _saveAndCommitExpense,
          ),
        ],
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
                          'Link to work trip',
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
                        'Keep this expense without a trip link.',
                        style: AppType.navLabel
                            .copyWith(fontWeight: FontWeight.w400),
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _linkedTripId = null;
                          _confirmedByUser = false;
                          _detailsChanged = true;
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
                                selectedTileColor: AppColor.brandTint,
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? AppColor.brandTintStrong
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
                                  '${Formatters.date(trip.date)} · $timeStr · ${Formatters.distance(trip.distanceKm)}',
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
                                        color: AppColor.brand, size: 20)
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

class _ScanStrip extends StatelessWidget {
  final VoidCallback? onTap;
  const _ScanStrip({required this.onTap});
  @override
  Widget build(BuildContext context) => Row(children: [
        const Icon(LucideIcons.receiptText,
            size: 22, color: AppColor.brandTintStrong),
        const SizedBox(width: 8),
        Expanded(
            child: Text('No receipt attached',
                style:
                    AppType.secondary.copyWith(color: AppColor.onNavyMuted))),
        const SizedBox(width: 6),
        Flexible(
            child: TextButton.icon(
                onPressed: onTap,
                style: TextButton.styleFrom(
                    foregroundColor: AppColor.brand,
                    backgroundColor: AppColor.brandTint,
                    padding: const EdgeInsets.symmetric(horizontal: 12)),
                icon: const Icon(LucideIcons.scanLine, size: 16),
                label: const Text('Attach receipt'))),
      ]);
}

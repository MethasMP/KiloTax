import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_expense.dart';
import '../../../services/ocr/receipt_audit_service.dart';
import '../../../services/ocr/receipt_document_classifier.dart';
import '../../../services/ocr/receipt_ocr_engine.dart';
import '../../../services/ocr/thermal_receipt_image_preprocessor.dart';
import '../../../services/receipts/receipt_document_integrity.dart';
import '../../../services/receipts/receipt_inbox_service.dart';
import '../../../services/receipts/receipt_pdf_import_service.dart';
import '../../../services/receipts/receipt_workflow_policy.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/layout/adaptive_action_page.dart';
import 'widgets/expense_landscape.dart';
import '../../widgets/tactile_primary_button.dart';
import 'expense_detail_screen.dart';
import 'widgets/receipt_inbox_draft_card.dart';

class ReceiptInboxScreen extends StatefulWidget {
  final AppState appState;
  final List<String> imagePaths;
  final ReceiptInboxService? inbox;
  final ReceiptOcrEngine? engine;
  final ThermalReceiptImagePreprocessor? preprocessor;
  const ReceiptInboxScreen(
      {super.key,
      required this.appState,
      this.imagePaths = const [],
      this.inbox,
      this.engine,
      this.preprocessor});
  @override
  State<ReceiptInboxScreen> createState() => _ReceiptInboxScreenState();
}

class _ReceiptInboxScreenState extends State<ReceiptInboxScreen> {
  ReceiptInboxService? _store;
  List<ReceiptDraft> _drafts = [];
  final Set<String> _selected = {}, _pages = {};
  late final String? _vehicleId = widget.appState.primaryVehicle?.id;
  late final String _account = widget.appState.currentUser?.id ?? 'guest';
  final _policy = const ReceiptWorkflowPolicy();
  bool _busy = true;
  String _status = 'Saving receipt photos…';
  String? _error;
  int _skipped = 0;
  bool get _sameAccount =>
      (widget.appState.currentUser?.id ?? 'guest') == _account;
  void _checkAccount() {
    if (!_sameAccount) {
      throw StateError('Account changed. Reopen the receipt inbox.');
    }
  }

  bool _unknownDate(ReceiptDraft d) =>
      d.purchaseDate == null &&
      (d.sourcePath != null || d.issues.contains('Choose purchase date'));
  List<String> _issues(ReceiptDraft d, [List<ReceiptDraft>? candidates]) {
    if (!d.processed) return d.issues;
    final confidence = d.expense.receiptAudit?.ocrConfidence;
    return {
      if (d.suspectedNonReceipt && !d.extractionReviewed)
        'This photo may not be a receipt — verify details or discard',
      ..._policy.reviewIssues(d.expense,
          purchaseDateUnknown: _unknownDate(d),
          extractionReviewed: d.extractionReviewed,
          duplicateReviewed: d.duplicateReviewed,
          trips: widget.appState.trips,
          others: [
            ...widget.appState.expenses,
            ...(candidates ?? _drafts).map((e) => e.expense)
          ]),
      if (confidence != null && confidence < 0.70 && !d.extractionReviewed)
        'Low OCR confidence (${(confidence * 100).round()}%) — verify merchant, date & total',
      if (d.pagePaths.length > 1 && !d.groupingReviewed)
        'Review combined pages as one receipt',
    }.toList();
  }

  Future<void> _persist(List<ReceiptDraft> next) async {
    _checkAccount();
    await _store!.save(next);
    _drafts = _store!.load().toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (_vehicleId == null) {
        throw StateError('Choose a vehicle before importing receipts.');
      }
      final store =
          widget.inbox ?? await ReceiptInboxService.open(_account, _vehicleId);
      _checkAccount();
      _store = store;
      if (widget.inbox == null) {
        for (final v in widget.appState.vehicles) {
          await ReceiptInboxService.open(_account, v.id);
        }
        await store.initialize();
      }
      // Replay only explicitly approved, revision-bound intents; IDs make replay idempotent.
      for (final e in await store.pendingCommits()) {
        _checkAccount();
        await widget.appState.saveWorkflowReceipt(e);
        await store.completeCommit(e.id);
      }
      _drafts = store.load().toList();
      await _persist(_drafts
          .where(
              (d) => !widget.appState.expenses.any((e) => e.id == d.expense.id))
          .toList());
      for (final path in widget.imagePaths) {
        _checkAccount();
        final draft = await store.retain(path, _vehicleId);
        _checkAccount();
        if (!_drafts.any((d) => d.documentId == draft.documentId) &&
            !widget.appState.expenses
                .any((e) => e.sha256Hash == draft.expense.sha256Hash)) {
          await _persist([..._drafts, draft]);
        } else {
          _skipped++;
        }
      }
      if (!mounted) return;
      await _readPending();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _busy = false;
        });
      }
    }
  }

  Future<void> _readPending({String? documentId}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final engine = widget.engine ?? ReceiptOcrEngineFactory.create();
      for (var i = 0; i < _drafts.length; i++) {
        if (!mounted) return;
        _checkAccount();
        final original = _drafts[i];
        if (documentId != null
            ? original.documentId != documentId
            : original.processed) {
          continue;
        }
        setState(
            () => _status = 'Reading receipt ${i + 1} of ${_drafts.length}…');
        ReceiptDraft result;
        try {
          final texts = <String>[], blocks = <Map<String, dynamic>>[];
          final rawBlocks = <ReceiptOcrBlock>[];
          ReceiptOcrExtraction? extraction;
          final rawReceiptPath = original.expense.receiptPath?.trim();
          final paths = original.pagePaths.isNotEmpty
              ? original.pagePaths
              : (rawReceiptPath != null && rawReceiptPath.isNotEmpty
                  ? [rawReceiptPath]
                  : <String>[]);
          if (paths.isEmpty) {
            throw StateError('Receipt image path is missing.');
          }
          final preprocessor =
              widget.preprocessor ?? const ThermalReceiptImagePreprocessor();
          for (var page = 0; page < paths.length; page++) {
            final pagePath = paths[page];
            final enhancedPath = '${pagePath}_enhanced.jpg';
            String? enhancedTempPath;
            try {
              final preprocessed = await preprocessor.preprocessReceipt(
                inputPath: pagePath,
                outputPath: enhancedPath,
              );
              final targetPath = preprocessed.enhancedPath;
              if (targetPath != pagePath) {
                enhancedTempPath = targetPath;
              }
              extraction = await engine.recognizeFile(targetPath);
            } finally {
              for (final candidate in {enhancedPath, enhancedTempPath}) {
                if (candidate == null || candidate == pagePath) continue;
                try {
                  final tempFile = File(candidate);
                  if (await tempFile.exists()) {
                    await tempFile.delete();
                  }
                } catch (_) {}
              }
            }
            _checkAccount();
            texts.add(extraction.text);
            rawBlocks.addAll(extraction.blocks);
            blocks.addAll(extraction.blocks.map((b) => {
                  'page': page + 1,
                  'text': b.text,
                  'bounds': b.bounds,
                  'score': b.score
                }));
          }
          final combinedText = texts.join('\n\n');
          final ocr = _policy.analyseWithContext(
            combinedText,
            blocks: rawBlocks,
            fallbackDate: original.capturedAt,
            trips: widget.appState.trips,
            existingExpenses: widget.appState.expenses,
          );
          final classification = const ReceiptDocumentClassifier().classify(
            rawText: combinedText,
            parsedAmount: ocr.amount,
            parsedMerchant: ocr.merchant,
          );
          final pageHashes = await ReceiptDocumentIntegrity.inspect(paths);
          final audit = await const ReceiptAuditService().create(
              merchant: ocr.merchant,
              amount: ocr.amount,
              category: ocr.category,
              date: ocr.parsedDate,
              currency: ocr.currency,
              abn: ocr.abn,
              invoiceNumber: ocr.invoiceNumber,
              gstAmount: ocr.gstAmount,
              imagePath: original.expense.receiptPath,
              ocrResult: ocr,
              engineId: extraction!.engine,
              engineVersion: extraction.version,
              blocks: blocks,
              capturedAt: original.capturedAt,
              extractedAt: extraction.extractedAt,
              existingAudit: original.expense.receiptAudit,
              detailsChanged: true,
              fieldValues: {
                'date': ocr.dateNeedsReview
                    ? null
                    : ocr.parsedDate?.toIso8601String(),
                'currency': ocr.currency,
                'pagePaths': paths,
                'pageHashes': pageHashes,
                'duplicateReviewed': false,
                'groupingReviewed': paths.length == 1
              });
          final expense = original.expense.copyWith(
              allocations: const [],
              amount: ocr.amount,
              supplier: ocr.merchant,
              date: ocr.date,
              category: ocr.category,
              gstAmount: ocr.gstAmount,
              currency: ocr.currency,
              supplierAbn: ocr.abn,
              invoiceNumber: ocr.invoiceNumber,
              receiptAudit: audit);
          result = original.copyWith(
              expense: expense,
              processed: true,
              purchaseDate: ocr.dateNeedsReview ? null : ocr.parsedDate,
              state: ReceiptDraftState.needsReview,
              extractionReviewed: false,
              duplicateReviewed: false,
              groupingReviewed: paths.length == 1,
              suspectedNonReceipt: !classification.isReceipt,
              issues: ocr.dateNeedsReview ? ['Choose purchase date'] : []);
          result = result.copyWith(issues: _issues(result));
        } catch (e) {
          result = original.copyWith(
              processed: false,
              state: ReceiptDraftState.failed,
              error: '$e',
              issues: [
                'Could not read image — retry or enter receipt details'
              ]);
        }
        _checkAccount();
        final next = [..._drafts]..[i] = result;
        await _persist(next);
        if (!mounted) return;
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        setState(() =>
            _error = 'Reading paused: $e. Saved drafts remain available.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(ReceiptDraft draft) async {
    final e = draft.expense;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ExpenseDetailScreen(
              appState: widget.appState,
              existingExpense: e,
              merchant: e.supplier ?? '',
              amount: e.amount,
              categoryName: e.category.displayName,
              receiptDate: e.date.year < 2020 ? DateTime.now() : e.date,
              purchaseDateUnknown: _unknownDate(draft) || !draft.processed,
              onSaveDraft: (updated) async {
                _checkAccount();
                final current =
                    _drafts.firstWhere((d) => d.documentId == draft.documentId);
                if (current.revision != draft.revision) {
                  throw StateError(
                      'This receipt changed. Reopen it before editing.');
                }
                var edited = updated;
                final editedPages = updated.receiptPath != e.receiptPath
                    ? (updated.receiptPath != null &&
                            updated.receiptPath!.trim().isNotEmpty
                        ? [updated.receiptPath!, ...current.pagePaths.skip(1)]
                        : <String>[])
                    : current.pagePaths;
                if (updated.receiptPath != e.receiptPath &&
                    editedPages.isNotEmpty) {
                  final hashes =
                      await ReceiptDocumentIntegrity.inspect(editedPages);
                  _checkAccount();
                  final replacementAudit =
                      await const ReceiptAuditService().create(
                    merchant: updated.supplier ?? '',
                    amount: updated.amount,
                    category: updated.category,
                    imagePath: updated.receiptPath,
                    existingAudit: updated.receiptAudit,
                    date: updated.date,
                    currency: updated.currency,
                    detailsChanged: true,
                    imageReplacementReviewed: true,
                    fieldValues: {
                      'pagePaths': editedPages,
                      'pageHashes': hashes
                    },
                  );
                  edited = updated.copyWith(receiptAudit: replacementAudit);
                }
                final revised = current.copyWith(
                    expense: edited,
                    processed: true,
                    purchaseDate: updated.date,
                    pagePaths: editedPages,
                    extractionReviewed: true,
                    duplicateReviewed: false,
                    groupingReviewed: true,
                    suspectedNonReceipt: false,
                    state: ReceiptDraftState.needsReview);
                final next = _drafts
                    .map((d) => d.documentId == current.documentId
                        ? revised.copyWith(issues: _issues(revised))
                        : d)
                    .toList();
                await _persist(next);
              },
            )));
    if (mounted) setState(() {});
  }

  Future<void> _resolveDuplicate(ReceiptDraft draft) async {
    final keep = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Is this a separate purchase?'),
                content: const Text(
                    'A receipt with matching details already exists. Keep this only if it represents a different purchase.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Back')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Keep separate purchase'))
                ]));
    if (keep != true || !mounted) return;
    final revised = draft.copyWith(duplicateReviewed: true);
    try {
      await _persist(_drafts
          .map((d) => d.documentId == draft.documentId
              ? revised.copyWith(issues: _issues(revised))
              : d)
          .toList());
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() {});
  }

  Future<void> _remove(ReceiptDraft draft) async {
    final remove = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Remove this draft?'),
                content: const Text(
                    'This removes the draft without creating an expense.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Keep')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Remove draft'))
                ]));
    if (remove != true || !mounted) return;
    try {
      await _persist(
          _drafts.where((d) => d.documentId != draft.documentId).toList());
      _selected.remove(draft.expense.id);
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() {});
  }

  Future<void> _group() async {
    setState(() => _busy = true);
    try {
      await _store!.groupDocuments(_pages.toList());
      _drafts = _store!.load().toList();
      _pages.clear();
      _selected.clear();
      if (mounted) await _readPending();
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _split(ReceiptDraft draft) async {
    try {
      await _store!.splitDocument(draft.documentId);
      _drafts = _store!.load().toList();
      if (mounted) await _readPending();
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() {});
  }

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _status = 'Saving selected receipts…';
      _error = null;
    });
    final batchId = 'batch_${DateTime.now().microsecondsSinceEpoch}';
    try {
      _checkAccount();
      final chosen =
          _drafts.where((d) => _selected.contains(d.expense.id)).toList();
      for (final d in chosen) {
        _checkAccount();
        final issues = _issues(d);
        if (issues.isNotEmpty) throw FormatException(issues.join('. '));
        final e = d.expense;
        final vehicle = widget.appState.vehicles
            .where((v) => v.id == e.vehicleId)
            .firstOrNull;
        if (vehicle == null) {
          throw StateError('Choose an available vehicle for this receipt.');
        }
        final pagePaths = d.pagePaths.isEmpty ? [e.receiptPath!] : d.pagePaths;
        final pageHashes = await ReceiptDocumentIntegrity.inspect(pagePaths,
            expectedHashes:
                (e.receiptAudit?.currentFields['pageHashes'] as List?)
                    ?.cast<String>());
        final audit = await const ReceiptAuditService().create(
            merchant: e.supplier ?? '',
            amount: e.amount,
            category: e.category,
            imagePath: e.receiptPath,
            date: e.date,
            currency: e.currency,
            abn: e.supplierAbn,
            invoiceNumber: e.invoiceNumber,
            gstAmount: e.gstAmount,
            existingAudit: e.receiptAudit,
            confirmedByUser: true,
            reviewedBy: _account,
            batchId: batchId,
            fieldValues: {
              'date': e.date.toIso8601String(),
              'currency': e.currency,
              'gstAmount': e.gstAmount,
              'allocations': e.allocations.map((a) => a.toJson()).toList(),
              'pagePaths': pagePaths,
              'pageHashes': pageHashes,
              'duplicateReviewed': d.duplicateReviewed,
              'groupingReviewed': d.groupingReviewed
            });
        _checkAccount();
        final cpk = vehicle.taxMethod == TaxMethod.centsPerKm &&
            e.category.isCarExpense &&
            !e.allocations.any((a) =>
                a.purpose == AllocationPurpose.work &&
                (a.category ?? e.category).isDirectlyDeductibleByDefault);
        final approved = e.copyWith(
            receiptAudit: audit,
            isVaultOnly: e.isVaultOnly || cpk,
            vaultReason:
                e.vaultReason ?? (cpk ? 'cents_per_km_running_cost' : null));
        if (_store!.database != null) await _store!.stageCommit(approved);
        _checkAccount();
        await widget.appState.saveWorkflowReceipt(approved, triggerSync: false);
        if (_store!.database != null) {
          await _store!.completeCommit(e.id);
          _drafts = _store!.load().toList();
        } else {
          await _persist(_drafts
              .where((item) => item.documentId != d.documentId)
              .toList());
        }
        _selected.remove(e.id);
      }
      widget.appState.triggerBackgroundSync();
      if (mounted && chosen.isNotEmpty) {
        if (_drafts.isEmpty && Navigator.of(context).canPop()) {
          Navigator.of(context).pop(true);
        }
        AppToast.show(
          context,
          'Saved ${chosen.length} receipt${chosen.length == 1 ? '' : 's'}',
          isError: false,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            'Some receipts could not be saved: $e. Retry to continue.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importPdfInvoice() async {
    if (_busy || _store == null || _vehicleId == null) return;
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      final path = picked?.path;
      if (path == null || path.isEmpty || !mounted) return;

      setState(() {
        _busy = true;
        _status = 'Importing PDF tax invoice…';
        _error = null;
      });

      final result = await ReceiptPdfImportService.importPdfFile(
        pdfFile: File(path),
        vehicleId: _vehicleId,
      );
      if (!mounted) return;

      if (!result.isSuccess || result.draft == null) {
        setState(() {
          _error = result.error ?? 'Could not import PDF tax invoice.';
          _busy = false;
        });
        return;
      }

      final draft = result.draft!;
      final isDuplicate = _drafts.any(
            (d) =>
                d.expense.sha256Hash != null &&
                d.expense.sha256Hash == draft.expense.sha256Hash,
          ) ||
          widget.appState.expenses.any(
            (e) =>
                e.sha256Hash != null &&
                e.sha256Hash == draft.expense.sha256Hash,
          );

      if (isDuplicate) {
        setState(() {
          _skipped++;
          _busy = false;
        });
        return;
      }

      await _persist([..._drafts, draft]);
      if (mounted) {
        setState(() => _busy = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'PDF import failed: $e';
          _busy = false;
        });
      }
    }
  }

  static const String _emailInAddress = 'receipts@kiloclaim.com.au';

  Future<void> _approveAllReady(List<ReceiptDraft> readyDrafts) async {
    if (_busy || readyDrafts.isEmpty) return;
    setState(() {
      _selected
        ..clear()
        ..addAll(readyDrafts.map((d) => d.expense.id));
    });
    await _confirm();
  }

  Future<void> _copyEmailInAddress() async {
    await Clipboard.setData(const ClipboardData(text: _emailInAddress));
    if (!mounted) return;
    AppHaptic.select();
    AppToast.show(context, 'Forwarding address copied');
  }

  String? _linkedTripLabelFor(ReceiptDraft draft) {
    final tripId = draft.expense.linkedTripId;
    if (tripId == null) return null;
    final trip = widget.appState.trips.where((t) => t.id == tripId).firstOrNull;
    if (trip == null) return 'Linked to work trip';
    final job = trip.jobReference?.trim() ?? '';
    return [
      if (trip.shareRoute && job.isNotEmpty) job else 'Trip',
      '${trip.distanceKm.toStringAsFixed(1)} km'
    ].join(' · ');
  }

  Widget _buildDraftCardWithActions(
    ReceiptDraft draft, {
    required bool isReadyLane,
    required List<String> issues,
  }) {
    final cardDraft = draft.copyWith(
      state: isReadyLane
          ? ReceiptDraftState.ready
          : (draft.state == ReceiptDraftState.failed
              ? ReceiptDraftState.failed
              : ReceiptDraftState.needsReview),
      issues: issues,
    );
    final hasDuplicateIssue =
        issues.any((s) => s.startsWith('Possible duplicate'));
    final isCombining = _pages.contains(draft.documentId);

    return Padding(
      padding: const EdgeInsets.only(bottom: S.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReceiptInboxDraftCard(
            draft: cardDraft,
            showSelection: isReadyLane,
            isSelected: _selected.contains(draft.expense.id),
            onSelectionChanged: _busy || !isReadyLane
                ? null
                : (value) => setState(() {
                      if (value == true) {
                        _selected.add(draft.expense.id);
                      } else {
                        _selected.remove(draft.expense.id);
                      }
                    }),
            onTap: _busy ? null : () => _edit(draft),
            onRetry: draft.state == ReceiptDraftState.failed && !_busy
                ? () => _readPending(documentId: draft.documentId)
                : null,
            onDiscard:
                draft.suspectedNonReceipt && !draft.extractionReviewed && !_busy
                    ? () => _remove(draft)
                    : null,
            linkedTripLabel: _linkedTripLabelFor(draft),
          ),
          const SizedBox(height: S.xs),
          Wrap(
            spacing: S.xs,
            runSpacing: S.xs,
            children: [
              if (hasDuplicateIssue)
                TextButton.icon(
                  onPressed: _busy ? null : () => _resolveDuplicate(draft),
                  icon: const Icon(LucideIcons.copyCheck, size: 14),
                  label: const Text('Review possible duplicate'),
                ),
              if (!isReadyLane)
                TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _readPending(documentId: draft.documentId),
                  icon: const Icon(LucideIcons.refreshCw, size: 14),
                  label: const Text('Read again'),
                ),
              FilterChip(
                label:
                    Text(isCombining ? 'Selected to combine' : 'Combine page'),
                selected: isCombining,
                onSelected: _busy
                    ? null
                    : (v) => setState(() {
                          if (v) {
                            _pages.add(draft.documentId);
                          } else {
                            _pages.remove(draft.documentId);
                          }
                        }),
              ),
              if (draft.groupId != null)
                TextButton.icon(
                  onPressed: _busy ? null : () => _split(draft),
                  icon: const Icon(LucideIcons.ungroup, size: 14),
                  label: const Text('Separate pages'),
                ),
              TextButton.icon(
                onPressed: _busy ? null : () => _remove(draft),
                style: TextButton.styleFrom(
                  foregroundColor: AppColor.critical,
                ),
                icon: const Icon(LucideIcons.trash2, size: 14),
                label: const Text('Remove'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final queuedDrafts = _drafts
        .where((d) => d.state == ReceiptDraftState.queued && !d.processed)
        .toList();
    final readyDrafts = _drafts
        .where((d) =>
            d.state == ReceiptDraftState.ready ||
            (d.processed && _issues(d).isEmpty))
        .toList();
    final readyIds = readyDrafts.map((d) => d.documentId).toSet();
    final needsReviewDrafts = _drafts
        .where((d) =>
            !readyIds.contains(d.documentId) &&
            (d.state == ReceiptDraftState.needsReview ||
                d.state == ReceiptDraftState.failed ||
                d.processed))
        .toList();

    final selected =
        readyDrafts.where((d) => _selected.contains(d.expense.id)).toList();
    final total = selected.fold<double>(0, (sum, d) => sum + d.expense.amount);
    final showProcessingPill = _busy || queuedDrafts.isNotEmpty;

    return AdaptiveActionPage(
      centerWhenFits: false,
      appBar: AppBar(
        title: const Text('Receipt drafts'),
        actions: [
          TextButton.icon(
            key: const ValueKey('import-pdf-invoice'),
            onPressed: _busy ? null : _importPdfInvoice,
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: const Text('Import PDF'),
          ),
        ],
      ),
      bodyBuilder: (context, budget) => Padding(
        padding: const EdgeInsets.fromLTRB(S.lg, S.md, S.lg, S.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExpenseLandscape(inbox: true, caption: 'Receipt inbox', values: [
              '${_drafts.length} ${_drafts.length == 1 ? 'draft' : 'drafts'}'
            ], stats: [
              (Icons.task_alt, '${readyDrafts.length} ready'),
              (
                Icons.edit_note,
                '${needsReviewDrafts.length} ${needsReviewDrafts.length == 1 ? 'needs' : 'need'} review'
              ),
            ]),
            const SizedBox(height: S.md),
            const Text(
                'Check the supplier, items, amount, currency, purchase and issue dates. Record the work purpose and work share. Combine photos of the same receipt before saving.',
                style: AppType.secondary),
            const SizedBox(height: S.md),
            AnimatedOpacity(
              opacity: showProcessingPill ? 1.0 : 0.0,
              duration: AppMotion.respecting(context, AppMotion.state),
              child: showProcessingPill
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: S.md),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: S.md,
                          vertical: S.sm,
                        ),
                        decoration: BoxDecoration(
                          color: AppColor.brandTint,
                          borderRadius: R.chipR,
                          border: Border.all(color: AppColor.brandTintStrong),
                        ),
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColor.brand,
                              ),
                            ),
                            const SizedBox(width: S.sm),
                            Expanded(
                              child: Text(
                                _busy
                                    ? _status
                                    : '${queuedDrafts.length} receipt(s) queued in background',
                                style: AppType.secondary.copyWith(
                                  color: AppColor.brand,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            InkWell(
              onTap: _copyEmailInAddress,
              borderRadius: R.controlR,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: S.md,
                  vertical: S.sm,
                ),
                decoration: BoxDecoration(
                  color: AppColor.surface,
                  borderRadius: R.controlR,
                  border: Border.all(color: AppColor.hairline),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.mail,
                      size: 16,
                      color: AppColor.inkMuted,
                    ),
                    const SizedBox(width: S.sm),
                    Expanded(
                      child: Text(
                        'Email receipts to $_emailInAddress',
                        style: AppType.secondary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: S.sm),
                    Text(
                      'Copy',
                      style: AppType.navLabel.copyWith(color: AppColor.brand),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: S.md),
            if (_error != null) ...[
              const SizedBox(height: S.md),
              Container(
                padding: const EdgeInsets.all(S.md),
                decoration: BoxDecoration(
                  color: AppColor.criticalTint,
                  borderRadius: R.controlR,
                  border: Border.all(color: AppColor.criticalTintStrong),
                ),
                child: Text(
                  _error!,
                  style:
                      AppType.secondary.copyWith(color: AppColor.criticalInk),
                ),
              ),
            ],
            if (_skipped > 0) ...[
              const SizedBox(height: S.sm),
              Text(
                'Skipped $_skipped photo(s) already retained.',
                style: AppType.secondary,
              ),
            ],
            if (!_busy && _drafts.any((d) => !d.processed)) ...[
              const SizedBox(height: S.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _readPending,
                  icon: const Icon(LucideIcons.sparkles, size: 16),
                  label: const Text('Read remaining receipts'),
                ),
              ),
            ],
            if (!_busy && _pages.length > 1) ...[
              const SizedBox(height: S.sm),
              FilledButton.tonal(
                onPressed: _group,
                child: Text(
                  'Combine ${_pages.length} selected pages as one receipt',
                ),
              ),
            ],
            if (readyDrafts.isNotEmpty) ...[
              const SizedBox(height: S.lg),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ready to Approve (${readyDrafts.length})',
                      style: AppType.cardTitle,
                    ),
                  ),
                  if (!_busy)
                    TextButton(
                      onPressed: () => setState(() {
                        if (selected.length == readyDrafts.length) {
                          _selected.clear();
                        } else {
                          _selected
                              .addAll(readyDrafts.map((d) => d.expense.id));
                        }
                      }),
                      child: Text(
                        selected.length == readyDrafts.length
                            ? 'Deselect all'
                            : 'Select all ready receipts',
                      ),
                    ),
                ],
              ),
              const SizedBox(height: S.sm),
              for (final d in readyDrafts)
                _buildDraftCardWithActions(
                  d,
                  isReadyLane: true,
                  issues: const [],
                ),
            ],
            if (needsReviewDrafts.isNotEmpty) ...[
              const SizedBox(height: S.lg),
              Text(
                'Needs Review (${needsReviewDrafts.length})',
                style: AppType.cardTitle,
              ),
              const SizedBox(height: S.sm),
              for (final d in needsReviewDrafts)
                _buildDraftCardWithActions(
                  d,
                  isReadyLane: false,
                  issues: _issues(d),
                ),
            ],
            if (!_busy && _drafts.isEmpty) ...[
              const SizedBox(height: S.xl),
              Container(
                padding: const EdgeInsets.all(S.lg),
                decoration: BoxDecoration(
                  color: AppColor.surface,
                  borderRadius: R.cardR,
                  border: Border.all(color: AppColor.hairline),
                ),
                child: const Text(
                  'No receipt drafts. Import a PDF or go back to scan a receipt.',
                  style: AppType.secondary,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ],
        ),
      ),
      bottomAction: readyDrafts.isEmpty
          ? null
          : TactilePrimaryButton(
              label: selected.isEmpty
                  ? 'Approve All Ready (${readyDrafts.length})'
                  : 'Save ${selected.length} ${selected.length == 1 ? 'expense' : 'expenses'} · AUD ${total.toStringAsFixed(2)}',
              leadingIcon: LucideIcons.checkCheck,
              baseColor: AppColor.brand,
              isLoading: _busy,
              onPressed: _busy
                  ? null
                  : (selected.isEmpty
                      ? () => _approveAllReady(readyDrafts)
                      : _confirm),
            ),
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/ocr/receipt_audit_service.dart';
import 'package:kiloclaim/services/ocr/receipt_intelligence_service.dart';
import 'package:kiloclaim/services/ocr/receipt_ocr_engine.dart';
import 'package:kiloclaim/services/ocr/receipt_pre_db_validator.dart';
import 'package:kiloclaim/services/receipts/receipt_document_integrity.dart';
import 'package:kiloclaim/services/storage/receipt_storage_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/expenses/expense_detail_screen.dart';
import 'package:kiloclaim/ui/screens/expenses/receipt_camera_screen.dart';
import 'package:kiloclaim/ui/screens/expenses/receipt_capture_coordinator.dart';
import 'package:kiloclaim/ui/screens/vehicle/vehicle_setup_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NonReceiptOcr implements ReceiptOcrEngine {
  @override
  Future<ReceiptOcrExtraction> recognizeFile(String path) async =>
      ReceiptOcrExtraction(
        text: 'Random landscape photo without totals',
        blocks: const [],
        engine: 'test',
        version: '1.0',
        extractedAt: DateTime(2026, 8, 1),
      );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      '#1 & #4: asyncOcrFuture preserves OCR audit trail, currency, and user-chosen category',
      (tester) async {
    final state = AppState();
    await state.addVehicle(
      Vehicle(
        id: 'v1',
        make: 'Toyota',
        model: 'Hilux',
        taxMethod: TaxMethod.logbook,
        initialOdometer: 10000,
      ),
    );
    addTearDown(state.dispose);

    final ocrCompleter = Completer<ReceiptOcrResult?>();

    await tester.pumpWidget(
      MaterialApp(
        home: ExpenseDetailScreen(
          appState: state,
          receiptDate: DateTime(2026, 8, 1),
          purchaseDateUnknown: false,
          asyncOcrFuture: ocrCompleter.future,
        ),
      ),
    );
    await tester.pump();

    // User picks a category before OCR finishes.
    await tester.ensureVisible(find.text('Fuel'));
    await tester.tap(find.text('Fuel'));
    await tester.pump();

    ocrCompleter.complete(
      ReceiptOcrResult(
        merchant: 'Bunnings Warehouse',
        amount: 64.50,
        category: ExpenseCategory.toolsMaterials,
        date: DateTime(2026, 8, 1),
        parsedDate: DateTime(2026, 8, 1),
        currency: 'AUD',
        rawText: 'BUNNINGS WAREHOUSE 64.50',
        confidence: 0.91,
        evidence: const ['ABN matched'],
      ),
    );
    await tester.pumpAndSettle();

    // Tap Save.
    final saveButton = find.text('Save');
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(state.expenses, hasLength(1));
    final saved = state.expenses.single;
    expect(saved.supplier, 'Bunnings Warehouse');
    expect(saved.amount, 64.50);
    expect(saved.currency, 'AUD');
    // User-selected category was not overwritten by OCR.
    expect(saved.category, ExpenseCategory.fuel);
    // OCR audit trail was preserved instead of dropped.
    expect(saved.receiptAudit, isNotNull);
    expect(saved.receiptAudit!.ocrConfidence, 0.91);
    expect(saved.receiptAudit!.rawOcrText, 'BUNNINGS WAREHOUSE 64.50');
    expect(saved.receiptAudit!.ocrMerchant, 'Bunnings Warehouse');
  });

  testWidgets(
      '#2: openCamera routes to VehicleSetupFlow first when no primary vehicle exists',
      (tester) async {
    final state = AppState();
    addTearDown(state.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  ReceiptCaptureCoordinator.openCamera(context, state),
              child: const Text('Scan'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();

    expect(find.byType(VehicleSetupFlow), findsOneWidget);
    expect(find.byType(ReceiptCameraScreen), findsNothing);
  });

  test('#3: saveWorkflowReceipt supports triggerSync: false for batch saves',
      () async {
    final state = AppState();
    await state.addVehicle(
      Vehicle(
        id: 'v1',
        make: 'Ford',
        model: 'Ranger',
        taxMethod: TaxMethod.logbook,
        initialOdometer: 5000,
      ),
    );
    addTearDown(state.dispose);

    final expense = VehicleExpense(
      id: 'exp_batch_1',
      vehicleId: 'v1',
      amount: 50.0,
      supplier: 'BP',
      category: ExpenseCategory.fuel,
      date: DateTime(2026, 5, 2),
    );

    await state.saveWorkflowReceipt(expense, triggerSync: false);
    expect(state.expenses, hasLength(1));
    expect(state.expenses.single.id, 'exp_batch_1');
    state.triggerBackgroundSync();
  });

  testWidgets(
      '#6: runSingleShotOcr suppresses non-receipt SnackBar when review screen closed',
      (tester) async {
    final state = AppState();
    addTearDown(state.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => ReceiptCaptureCoordinator.runSingleShotOcr(
                context: context,
                appState: state,
                imagePath: '/tmp/non_receipt.jpg',
                ocrEngine: _NonReceiptOcr(),
                preprocessor: null,
                canShowBanner: () => false,
              ),
              child: const Text('Run OCR'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Run OCR'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('This photo may not be a receipt.'),
      findsNothing,
    );
  });

  test('#10: ReceiptDocumentIntegrity validates PDF tax invoices without image codec crash',
      () async {
    final dir = await Directory.systemTemp.createTemp('kiloclaim_pdf_int_');
    addTearDown(() => dir.delete(recursive: true));

    final validPdf = File('${dir.path}/invoice.pdf');
    await validPdf.writeAsBytes('%PDF-1.4\n1 0 obj\n<<>>\nendobj\n'.codeUnits);

    final hashes = await ReceiptDocumentIntegrity.inspect([validPdf.path]);
    expect(hashes, hasLength(1));

    final corruptPdf = File('${dir.path}/corrupt.pdf');
    await corruptPdf.writeAsBytes('not a pdf file'.codeUnits);

    await expectLater(
      ReceiptDocumentIntegrity.inspect([corruptPdf.path]),
      throwsA(isA<FormatException>()),
    );
  });

  test(
      'RED/BLUE #1 & #4: ReceiptAuditService confirms PDFs and ignores metadata-only keys in corrections',
      () async {
    final dir = await Directory.systemTemp.createTemp('kiloclaim_audit_pdf_');
    addTearDown(() => dir.delete(recursive: true));

    final pdf = File('${dir.path}/tax_invoice.pdf');
    await pdf.writeAsBytes('%PDF-1.4\n1 0 obj\n<<>>\nendobj\n'.codeUnits);

    final audit = await const ReceiptAuditService().create(
      merchant: 'Bunnings',
      amount: 88.0,
      category: ExpenseCategory.toolsMaterials,
      imagePath: pdf.path,
      date: DateTime(2026, 8, 1),
      currency: 'AUD',
      ocrResult: ReceiptOcrResult(
        merchant: 'Bunnings',
        amount: 88.0,
        category: ExpenseCategory.toolsMaterials,
        date: DateTime(2026, 8, 1),
        parsedDate: DateTime(2026, 8, 1),
        currency: 'AUD',
        confidence: 0.9,
        evidence: const ['PDF'],
        rawText: 'BUNNINGS 88.00',
      ),
      confirmedByUser: true,
      fieldValues: {
        'pagePaths': [pdf.path],
        'pageHashes': ['abc'],
        'duplicateReviewed': false,
        'groupingReviewed': true,
      },
    );

    expect(audit.reviewStatus, ReceiptReviewStatus.confirmed);
    expect(audit.corrections, isEmpty);
    expect(audit.correctionReasons, isEmpty);
  });

  test(
      'RED #5: ReceiptPreDbValidator includes Supplier name in missingAtoItems when merchant is empty',
      () {
    final result = const ReceiptPreDbValidator().validateAndSanitize(
      ocrResult: ReceiptOcrResult(
        merchant: '',
        amount: 45.0,
        date: DateTime(2026, 8, 1),
        category: ExpenseCategory.fuel,
        confidence: 0.85,
        evidence: const ['Total detected'],
        rawText: 'UNLEADED 45.00',
        currency: 'AUD',
      ),
    );

    expect(result.sanitizedMerchant, 'Fuel & Vehicle Expense');
    expect(result.atoReport.missingItems, contains('Supplier name'));
    expect(result.atoReport.score, lessThan(5));
  });

  test(
      'RED #2: ReceiptStorageService preserves .pdf cache extension and strips leading bucket in downloadBinary',
      () async {
    final dir = await Directory.systemTemp.createTemp('kiloclaim_storage_pdf_');
    addTearDown(() => dir.delete(recursive: true));

    final pdfCache = ReceiptStorageService.getCachedReceiptFile(
      cacheDirectory: dir,
      sha256Hash: 'deadbeef',
      fallbackId: 'exp_1',
      remotePath: 'user1/exp_1.pdf',
    );
    expect(pdfCache.path, endsWith('deadbeef.pdf'));

    Uri? requestedUri;
    final client = MockClient((req) async {
      requestedUri = req.url;
      return http.Response.bytes([1, 2, 3], 200);
    });
    final service = ReceiptStorageService(
      supabaseUrl: 'https://example.supabase.co',
      anonKey: 'anon',
      httpClient: client,
    );
    await service.downloadBinary(remotePath: 'receipts/user1/exp_1.pdf');
    expect(
      requestedUri?.path,
      '/storage/v1/object/authenticated/receipts/user1/exp_1.pdf',
    );
  });
}

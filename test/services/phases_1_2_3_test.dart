import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/bank_transaction.dart';
import 'package:kiloclaim/data/models/supplier_rule.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/bank/bank_match_engine.dart';
import 'package:kiloclaim/services/bank/bank_statement_parser.dart';
import 'package:kiloclaim/services/engine/accountant_workpaper_generator.dart';
import 'package:kiloclaim/core/constants/app_constants.dart';
import 'package:kiloclaim/services/engine/accounting_csv_exporter.dart';
import 'package:kiloclaim/services/engine/tax_pack_builder.dart';
import 'package:kiloclaim/services/ocr/australian_business_register_service.dart';
import 'package:kiloclaim/services/ocr/receipt_intelligence_service.dart';
import 'package:kiloclaim/services/ocr/receipt_pre_db_validator.dart';
import 'package:kiloclaim/services/ocr/supplier_rule_service.dart';
import 'package:kiloclaim/services/sync/sync_engine_service.dart';
import 'package:kiloclaim/services/tax/bas_summary_service.dart';

void main() {
  group('Phase 1: Schema Decoupling & Nullable vehicleId', () {
    test('VehicleExpense supports null vehicleId, ExpenseScope, and TaxCode roundtrip', () {
      final expense = VehicleExpense(
        id: 'exp-biz-1',
        vehicleId: null,
        expenseScope: ExpenseScope.business,
        amount: 220.00,
        gstAmount: 20.00,
        category: ExpenseCategory.toolsMaterials,
        date: DateTime(2026, 3, 15),
        supplier: 'Bunnings Warehouse',
        allocations: const [
          ReceiptAllocation(
            description: 'Cordless Drill',
            amount: 198.00,
            gstAmount: 18.00,
            category: ExpenseCategory.toolsMaterials,
            purpose: AllocationPurpose.work,
            taxCode: TaxCode.gst,
          ),
          ReceiptAllocation(
            description: 'Bottled Water',
            amount: 22.00,
            gstAmount: 0.00,
            category: ExpenseCategory.otherBusiness,
            purpose: AllocationPurpose.work,
            taxCode: TaxCode.gstFree,
          ),
        ],
      );

      final roundtrip = VehicleExpense.fromJson(expense.toJson());
      expect(roundtrip.vehicleId, isNull);
      expect(roundtrip.expenseScope, ExpenseScope.business);
      expect(roundtrip.allocations.length, 2);
      expect(roundtrip.allocations[0].taxCode, TaxCode.gst);
      expect(roundtrip.allocations[1].taxCode, TaxCode.gstFree);
      expect(roundtrip.allocationError, isNull);

      final components = roundtrip.claimComponents.toList();
      expect(components.length, 2);
      expect(components[0].vehicleId, isNull);
      expect(components[0].expenseScope, ExpenseScope.business);
    });

    test('SyncEngineService and AccountantWorkpaperGenerator handle null vehicleId safely', () {
      final expense = VehicleExpense(
        id: 'exp-job-1',
        vehicleId: null,
        expenseScope: ExpenseScope.job,
        amount: 55.00,
        gstAmount: 5.00,
        category: ExpenseCategory.tollsParking,
        date: DateTime(2026, 3, 16),
        supplier: 'Linkt',
      );

      final dedupKey = SyncEngineService.generateExpenseDedupKey(expense);
      expect(dedupKey, isNotEmpty);

      final workpaper = AccountantWorkpaperGenerator().generateWorkpaper(
        clientName: 'Test Tradie',
        abn: '51824753556',
        vehicleModel: 'None',
        trips: const [],
        expenses: [expense],
        financialYear: '2025-26',
      );
      expect(workpaper, contains('exp-job-1'));
    });
  });

  group('Phase 2: ATO Compliance & Supplier Rules', () {
    const validator = ReceiptPreDbValidator();
    final now = DateTime(2026, 4, 1);

    test('ABR online lookup with isGstRegistered == false blocks GST credit', () {
      final ocr = ReceiptOcrResult(
        confidence: 0.95,
        evidence: const [],
        currency: 'AUD',
        merchant: 'Sole Trader Bob',
        amount: 110.00,
        gstAmount: 10.00,
        date: DateTime(2026, 3, 20),
        abn: '51824753556',
        category: ExpenseCategory.toolsMaterials,
        rawText: 'Tax Invoice\nSole Trader Bob\nABN 51 824 753 556',
      );
      const abrRecord = AbrEntityRecord(
        abn: '51824753556',
        entityName: 'Sole Trader Bob',
        isGstRegistered: false,
        isVerified: true,
        fromOnlineLookup: true,
      );

      final result = validator.validateAndSanitize(
        ocrResult: ocr,
        abrRecord: abrRecord,
        currentSystemTime: now,
      );

      expect(result.severity, ValidationSeverity.needsReview);
      expect(result.recommendedCappedGst, 0.0);
      expect(
        result.warningMessages.any((w) => w.contains('not GST-registered')),
        isTrue,
      );
    });

    test('Offline ABR fallback does not block GST credit', () {
      final ocr = ReceiptOcrResult(
        confidence: 0.95,
        evidence: const [],
        currency: 'AUD',
        merchant: 'Sole Trader Bob',
        amount: 110.00,
        gstAmount: 10.00,
        date: DateTime(2026, 3, 20),
        abn: '51824753556',
        category: ExpenseCategory.toolsMaterials,
        rawText: 'Tax Invoice\nSole Trader Bob\nABN 51 824 753 556',
      );
      const abrOffline = AbrEntityRecord(
        abn: '51824753556',
        entityName: 'ABN 51 824 753 556',
        isGstRegistered: null,
        isVerified: true,
        fromOnlineLookup: false,
      );

      final result = validator.validateAndSanitize(
        ocrResult: ocr,
        abrRecord: abrOffline,
        currentSystemTime: now,
      );

      expect(result.recommendedCappedGst, isNull);
      expect(result.severity, ValidationSeverity.valid);
    });

    test('ATO \$82.50 Tax Invoice wording boundary (82.50 vs 82.51)', () {
      final atBoundary = ReceiptOcrResult(
        confidence: 0.95,
        evidence: const [],
        currency: 'AUD',
        merchant: 'Local Hardware',
        amount: 82.50,
        gstAmount: 7.50,
        date: DateTime(2026, 3, 20),
        abn: '51824753556',
        category: ExpenseCategory.toolsMaterials,
        rawText: 'Receipt\nLocal Hardware\nTotal 82.50',
      );
      final overBoundary = ReceiptOcrResult(
        confidence: 0.95,
        evidence: const [],
        currency: 'AUD',
        merchant: 'Local Hardware',
        amount: 82.51,
        gstAmount: 7.50,
        date: DateTime(2026, 3, 20),
        abn: '51824753556',
        category: ExpenseCategory.toolsMaterials,
        rawText: 'Receipt\nLocal Hardware\nTotal 82.51',
      );

      final resAt = validator.validateAndSanitize(
        ocrResult: atBoundary,
        currentSystemTime: now,
      );
      final resOver = validator.validateAndSanitize(
        ocrResult: overBoundary,
        currentSystemTime: now,
      );

      expect(
        resAt.warningMessages.any((w) => w.contains('Tax Invoice')),
        isFalse,
      );
      expect(resOver.severity, ValidationSeverity.needsReview);
      expect(
        resOver.warningMessages,
        contains('Missing "Tax Invoice" wording required over \$82.50'),
      );
    });

    test('ATO \$1,000.00+ buyer identity / ABN boundary (999.99 vs 1000.00)', () {
      final underThousand = ReceiptOcrResult(
        confidence: 0.95,
        evidence: const [],
        currency: 'AUD',
        merchant: 'Trade Depot',
        amount: 999.99,
        gstAmount: 90.91,
        date: DateTime(2026, 3, 20),
        abn: '51824753556',
        category: ExpenseCategory.toolsMaterials,
        rawText: 'Tax Invoice\nTrade Depot\nABN 51 824 753 556',
      );
      final atThousandNoBuyer = ReceiptOcrResult(
        confidence: 0.95,
        evidence: const [],
        currency: 'AUD',
        merchant: 'Trade Depot',
        amount: 1000.00,
        gstAmount: 90.91,
        date: DateTime(2026, 3, 20),
        abn: '51824753556',
        category: ExpenseCategory.toolsMaterials,
        rawText: 'Tax Invoice\nTrade Depot\nABN 51 824 753 556',
      );
      final atThousandWithBuyer = ReceiptOcrResult(
        confidence: 0.95,
        evidence: const [],
        currency: 'AUD',
        merchant: 'Trade Depot',
        amount: 1000.00,
        gstAmount: 90.91,
        date: DateTime(2026, 3, 20),
        abn: '51824753556',
        category: ExpenseCategory.toolsMaterials,
        rawText:
            'Tax Invoice\nTrade Depot\nABN 51 824 753 556\nBuyer ABN 53 004 085 616',
      );

      final resUnder = validator.validateAndSanitize(
        ocrResult: underThousand,
        currentSystemTime: now,
      );
      final resNoBuyer = validator.validateAndSanitize(
        ocrResult: atThousandNoBuyer,
        buyerAbn: '53004085616',
        currentSystemTime: now,
      );
      final resWithBuyer = validator.validateAndSanitize(
        ocrResult: atThousandWithBuyer,
        buyerAbn: '53004085616',
        currentSystemTime: now,
      );

      expect(
        resUnder.warningMessages.any((w) => w.contains('\$1,000+')),
        isFalse,
      );
      expect(resNoBuyer.severity, ValidationSeverity.needsReview);
      expect(
        resNoBuyer.warningMessages,
        contains(
            'Receipts \$1,000+ require buyer identity or ABN for ATO tax invoice compliance'),
      );
      expect(resWithBuyer.severity, ValidationSeverity.valid);
    });

    test('SupplierRuleService prioritizes ABN over pattern and upserts overrides', () {
      const service = SupplierRuleService();
      final t0 = DateTime.utc(2026, 3, 1);
      final rules = [
        SupplierRule(
          id: 'r1',
          abn: '51824753556',
          matchPattern: 'bunnings',
          defaultCategory: ExpenseCategory.toolsMaterials,
          defaultScope: ExpenseScope.job,
          defaultTaxCode: TaxCode.gst,
          hitCount: 3,
          createdAt: t0,
          updatedAt: t0,
        ),
        SupplierRule(
          id: 'r2',
          abn: null,
          matchPattern: 'bunnings warehouse',
          defaultCategory: ExpenseCategory.otherBusiness,
          defaultScope: ExpenseScope.business,
          defaultTaxCode: TaxCode.gst,
          hitCount: 1,
          createdAt: t0,
          updatedAt: t0,
        ),
      ];

      // ABN match wins over longer pattern match
      final byAbn = service.matchRule(
        rules: rules,
        supplierAbn: '51 824 753 556',
        supplierName: 'Bunnings Warehouse Alexandria',
      );
      expect(byAbn?.id, 'r1');

      // Longest pattern match wins when ABN is absent
      final byPattern = service.matchRule(
        rules: rules,
        supplierName: 'Bunnings Warehouse Alexandria',
      );
      expect(byPattern?.id, 'r2');

      // Upsert increments hitCount on match and inserts new when unseen
      final updated = service.upsertRuleFromUserOverride(
        existingRules: rules,
        supplierAbn: '51824753556',
        supplierName: 'Bunnings',
        category: ExpenseCategory.toolsMaterials,
        scope: ExpenseScope.business,
        taxCode: TaxCode.gst,
        now: DateTime.utc(2026, 3, 2),
      );
      expect(updated.length, 2);
      expect(updated.first.hitCount, 4);
      expect(updated.first.defaultScope, ExpenseScope.business);
    });
  });

  group('Phase 3: Bank Match, BAS G11/1B & Xero/MYOB Export', () {
    test('BankStatementParser parses CSV & OFX and deduplicates idempotently', () {
      const parser = BankStatementParser();
      const csv = '''
Date,Amount,Description,FITID
15/03/2026,-110.00,"BUNNINGS WAREHOUSE ALEXANDRIA",FIT001
16/03/2026,(55.50),"LINKT TOLLS",FIT002
''';
      final firstPass = parser.parseAndDeduplicate(content: csv);
      expect(firstPass.length, 2);
      expect(firstPass[0].amount, -110.00);
      expect(firstPass[0].isDebit, isTrue);
      expect(firstPass[1].amount, -55.50);

      // Re-importing same CSV yields 0 new transactions
      final secondPass =
          parser.parseAndDeduplicate(content: csv, existing: firstPass);
      expect(secondPass, isEmpty);

      // OFX parsing
      const ofx = '''
<OFX>
<BANKTRANLIST>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20260318000000
<TRNAMT>-88.00
<FITID>OFX100
<NAME>AMPOL
<MEMO>FUEL SYDNEY
</STMTTRN>
</BANKTRANLIST>
</OFX>
''';
      final ofxTxs = parser.parseAndDeduplicate(content: ofx);
      expect(ofxTxs.length, 1);
      expect(ofxTxs.first.fitId, 'OFX100');
      expect(ofxTxs.first.amount, -88.00);
      expect(ofxTxs.first.description, 'AMPOL - FUEL SYDNEY');
    });

    test('BankMatchEngine performs 3-way match and flags Missing Receipt debits', () {
      const engine = BankMatchEngine();
      final tx1 = BankTransaction(
        id: 'b1',
        postedDate: DateTime(2026, 3, 16),
        amount: -110.00,
        description: 'BUNNINGS WAREHOUSE',
        dedupHash: 'h1',
      );
      final txUnmatched = BankTransaction(
        id: 'b2',
        postedDate: DateTime(2026, 3, 17),
        amount: -42.00,
        description: 'UNKNOWN MERCHANT',
        dedupHash: 'h2',
      );
      final exp1 = VehicleExpense(
        id: 'e1',
        vehicleId: null,
        expenseScope: ExpenseScope.job,
        amount: 110.00,
        gstAmount: 10.00,
        category: ExpenseCategory.toolsMaterials,
        date: DateTime(2026, 3, 15),
        supplier: 'Bunnings',
        linkedTripId: 't1',
      );
      final trip1 = Trip(
        id: 't1',
        vehicleId: 'v1',
        date: DateTime(2026, 3, 15),
        distanceKm: 18.5,
        classification: TripClassification.business,
        purpose: 'Site supply run',
      );

      final candidates = engine.findCandidates(
        transactions: [tx1, txUnmatched],
        expenses: [exp1],
        trips: [trip1],
      );
      expect(candidates.length, 1);
      expect(candidates.first.expense.id, 'e1');
      expect(candidates.first.trip?.id, 't1');

      final matched = engine.confirmMatch(
        transaction: tx1,
        expense: exp1,
        trip: trip1,
      );
      expect(matched.matchStatus, BankMatchStatus.matched);
      expect(matched.matchedExpenseId, 'e1');
      expect(matched.matchedTripId, 't1');

      final missing = engine.missingReceiptDebits([matched, txUnmatched]);
      expect(missing.length, 1);
      expect(missing.first.transaction.id, 'b2');
      expect(missing.first.flag, 'Missing Receipt');
    });

    test('BasSummaryService computes exact integer-cent G11 and 1B', () {
      const basService = BasSummaryService();
      final expenses = [
        // Included: vehicle-independent business expense with GST
        VehicleExpense(
          id: 'e1',
          vehicleId: null,
          expenseScope: ExpenseScope.business,
          amount: 110.00,
          gstAmount: 10.00,
          category: ExpenseCategory.toolsMaterials,
          date: DateTime(2026, 2, 10),
          supplierAbn: '51824753556',
        ),
        // Excluded from 1B: supplier not GST-registered on ABR
        VehicleExpense(
          id: 'e2',
          vehicleId: null,
          expenseScope: ExpenseScope.business,
          amount: 55.00,
          gstAmount: 5.00,
          category: ExpenseCategory.otherBusiness,
          date: DateTime(2026, 2, 12),
          supplierAbn: '11111111111',
        ),
        // Excluded completely: CPK vehicle car-running expense
        VehicleExpense(
          id: 'e3',
          vehicleId: 'v-cpk',
          expenseScope: ExpenseScope.vehicle,
          amount: 99.00,
          gstAmount: 9.00,
          category: ExpenseCategory.fuel,
          date: DateTime(2026, 2, 14),
        ),
        // Excluded completely: vault-only
        VehicleExpense(
          id: 'e4',
          vehicleId: null,
          expenseScope: ExpenseScope.business,
          amount: 44.00,
          gstAmount: 4.00,
          category: ExpenseCategory.toolsMaterials,
          date: DateTime(2026, 2, 15),
          isVaultOnly: true,
        ),
      ];

      final range = BasSummaryService.quarterDateRange(
        '2025-26',
        BasQuarter.q3JanMar,
      );
      final summary = basService.summarize(
        expenses: expenses,
        vehicleMethods: const {'v-cpk': TaxMethod.centsPerKm},
        gstRegisteredByAbn: const {'11111111111': false, '51824753556': true},
        periodStart: range.start,
        periodEndExclusive: range.endExclusive,
      );

      expect(summary.g11Cents, 16500); // $110.00 + $55.00
      expect(summary.label1bCents, 1000); // $10.00 only
      expect(summary.includedLineCount, 2);
    });

    test('AccountingCsvExporter builds RFC-4180 Xero and MYOB CSVs reconciling to the cent', () {
      const exporter = AccountingCsvExporter();
      final expenses = [
        VehicleExpense(
          id: 'e1',
          vehicleId: null,
          expenseScope: ExpenseScope.business,
          amount: 110.00,
          gstAmount: 10.00,
          category: ExpenseCategory.toolsMaterials,
          date: DateTime(2026, 3, 15),
          supplier: 'Bunnings, "Alexandria"',
          invoiceNumber: 'INV-100',
          allocations: const [
            ReceiptAllocation(
              description: 'Drill & Bits',
              amount: 110.00,
              gstAmount: 10.00,
              category: ExpenseCategory.toolsMaterials,
              purpose: AllocationPurpose.work,
              taxCode: TaxCode.gst,
            ),
          ],
        ),
      ];

      final xero = exporter.buildXeroBillsCsv(expenses);
      expect(xero, contains('"Bunnings, ""Alexandria"""'));
      expect(xero, contains('2026-03-15'));
      expect(xero, contains('100.00,469,GST on Expenses,10.00,110.00'));

      final myob = exporter.buildMyobPurchasesCsv(expenses);
      expect(myob, contains('15/03/2026'));
      expect(myob, contains('100.00,GST,10.00,110.00'));
    });

    test('TaxPackBuilder writes Exports/xero_bills.csv and myob_purchases.csv when includeAccountingCsvExports is true', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = await Directory.systemTemp.createTemp('tax_pack_csv_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final vehicle = Vehicle(
        payloadKg: 900, seatingCapacity: 5, id: 'v-pack',
        make: 'Toyota',
        model: 'Hilux',
        regoPlate: 'CSV123',
        taxMethod: TaxMethod.logbook,
      );
      final expense = VehicleExpense(
        id: 'e-pack-1',
        vehicleId: vehicle.id,
        expenseScope: ExpenseScope.vehicle,
        amount: 110.00,
        gstAmount: 10.00,
        category: ExpenseCategory.fuel,
        date: DateTime(2026, 8, 15),
        supplier: 'Ampol',
      );
      final taxRule = AppConstants.activeTaxRule;

      final artifact = await const TaxPackBuilder().build(
        vehicle: vehicle,
        taxRule: taxRule,
        trips: const [],
        expenses: [expense],
        outputDirectory: tempDir,
        includeAccountingCsvExports: true,
      );

      final archive = ZipDecoder().decodeBytes(await artifact.file.readAsBytes());
      final fileNames = archive.files.map((f) => f.name).toSet();
      expect(fileNames, contains('Exports/xero_bills.csv'));
      expect(fileNames, contains('Exports/myob_purchases.csv'));

      final xeroFile = archive.files.firstWhere((f) => f.name == 'Exports/xero_bills.csv');
      final xeroText = utf8.decode(xeroFile.content as List<int>);
      expect(xeroText, contains('Ampol'));
      expect(xeroText, contains('100.00,449,GST on Expenses,10.00,110.00'));
    });
  });
}

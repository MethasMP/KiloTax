import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiloclaim/data/models/vehicle.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/engine/xero_export_service.dart';
import 'package:kiloclaim/services/ocr/australian_business_register_service.dart';
import 'package:kiloclaim/services/ocr/vision_receipt_fallback_engine.dart';
import 'package:kiloclaim/services/receipts/receipt_pdf_import_service.dart';

void main() {
  group('Receipt P0: VisionReceiptFallbackEngine (Tier-2 LLM Fallback)', () {
    test('parses valid Vision JSON, verifies ABN Mod-89 and GST consistency', () {
      final result = VisionReceiptFallbackEngine.parseStructuredPayload({
        'merchant': 'Bunnings Warehouse Richmond',
        'abn': '26 008 672 179',
        'total': 110.00,
        'gst': 10.00,
        'date': '2026-10-14',
        'currency': 'AUD',
        'invoiceNumber': 'INV-88412',
        'category': 'tools_materials',
        'confidence': 0.94,
        'hasMixedItems': false,
      });

      expect(result, isNotNull);
      expect(result!.merchant, equals('Bunnings Warehouse Richmond'));
      expect(result.amount, equals(110.00));
      expect(result.gstAmount, equals(10.00));
      expect(result.abn, equals('26 008 672 179'));
      expect(result.category, equals(ExpenseCategory.toolsMaterials));
      expect(result.isHighConfidence, isTrue);
      expect(result.evidence, contains('tier2_vision_llm'));
      expect(result.evidence, contains('abn_mod89_verified'));
    });

    test('returns null cleanly when endpoint is not configured', () async {
      final engine = VisionReceiptFallbackEngine(endpointUrl: '');
      expect(engine.isConfigured, isFalse);
      final res = await engine.parseImage('/nonexistent/receipt.jpg');
      expect(res, isNull);
    });
  });

  group('Receipt P0: AustralianBusinessRegisterService (ABR + GST Status)', () {
    tearDown(() {
      AustralianBusinessRegisterService.clearCache();
    });

    test('resolves entity name and GST registration from ABR JSONP response and caches it', () async {
      int calls = 0;
      final mockClient = MockClient((req) async {
        calls++;
        return http.Response(
          'callback({"Abn":"51824753556","AbnStatus":"Active","EntityName":"BUNNINGS GROUP LIMITED","Gst":"2000-07-01"})',
          200,
        );
      });

      final service = AustralianBusinessRegisterService(
        client: mockClient,
        proxyUrl: 'https://abr.kiloclaim.com.au/lookup',
      );

      final r1 = await service.lookupAbn(rawAbn: '51 824 753 556');
      final r2 = await service.lookupAbn(rawAbn: '51824753556');

      expect(r1.isVerified, isTrue);
      expect(r1.entityName, equals('BUNNINGS GROUP LIMITED'));
      expect(r1.isGstRegistered, isTrue);
      expect(r1.fromOnlineLookup, isTrue);
      expect(r2.entityName, equals('BUNNINGS GROUP LIMITED'));
      expect(calls, equals(1), reason: 'Second lookup must hit cache');
    });

    test('falls back to Mod-89 offline verification when unconfigured', () async {
      const service = AustralianBusinessRegisterService(proxyUrl: '', abrGuid: '');
      final record = await service.lookupAbn(rawAbn: '51 824 753 556');
      expect(record.isVerified, isTrue);
      expect(record.entityName, equals('ABN 51 824 753 556'));
      expect(record.isGstRegistered, isNull);
      expect(record.fromOnlineLookup, isFalse);
    });
  });

  group('Receipt P0: XeroExportService Accounting Hygiene', () {
    final vehicle = Vehicle(
      id: 'v1',
      make: 'Ford',
      model: 'Ranger',
      regoPlate: 'ABC123',
      initialOdometer: 10000,
    );

    test('maps categories to correct Xero account codes, applies BAS Excluded to Rego/Interest, and scales by businessPercentage', () {
      final expenses = [
        VehicleExpense(
          id: 'e_tools',
          vehicleId: 'v1',
          category: ExpenseCategory.toolsMaterials,
          amount: 200.0,
          gstAmount: 18.18,
          businessPercentage: 100,
          date: DateTime(2026, 10, 10),
          supplier: 'Bunnings',
        ),
        VehicleExpense(
          id: 'e_rego',
          vehicleId: 'v1',
          category: ExpenseCategory.rego,
          amount: 800.0,
          businessPercentage: 75,
          date: DateTime(2026, 10, 12),
          supplier: 'VicRoads',
        ),
        VehicleExpense(
          id: 'e_deleted',
          vehicleId: 'v1',
          category: ExpenseCategory.fuel,
          amount: 99.0,
          date: DateTime(2026, 10, 13),
          supplier: 'BP',
          deletedAt: DateTime(2026, 10, 14),
        ),
        VehicleExpense(
          id: 'e_vault',
          vehicleId: 'v1',
          category: ExpenseCategory.fuel,
          amount: 88.0,
          date: DateTime(2026, 10, 14),
          supplier: 'Shell',
          isVaultOnly: true,
        ),
      ];

      final csv = XeroExportService.generateBillsCsv(
        expenses: expenses,
        vehicle: vehicle,
      );
      final lines = csv.trim().split('\n');

      // Header + 2 active deductible rows (deleted & vaultOnly excluded)
      expect(lines.length, equals(3));
      // Bunnings tools -> account 429, GST on Expenses, 200.00
      expect(lines[1], contains('Bunnings'));
      expect(lines[1], contains(',200.00,'));
      expect(lines[1], contains(',429,GST on Expenses'));
      // VicRoads Rego -> account 489, BAS Excluded, 75% of 800 = 600.00
      expect(lines[2], contains('VicRoads'));
      expect(lines[2], contains(',600.00,'));
      expect(lines[2], contains(',489,BAS Excluded'));
    });
  });

  group('Receipt P1: ReceiptPdfImportService', () {
    test('extracts text from FlateDecode PDF tax invoice and creates ReceiptDraft with SHA-256', () async {
      final tmpDir = await Directory.systemTemp.createTemp('kiloclaim_pdf_test');
      try {
        final pdfStream = zlib.encode(latin1.encode(
          'BT (BUNNINGS WAREHOUSE PTY LTD) Tj (ABN 51 824 753 556) Tj (TAX INVOICE #INV-9910) Tj (DATE 15/10/2026) Tj (TOTAL AUD 220.00) Tj (GST 20.00) Tj ET',
        ));
        final pdfBytes = <int>[
          ...latin1.encode('%PDF-1.4\n1 0 obj\n<< /Length ${pdfStream.length} /Filter /FlateDecode >>\nstream\n'),
          ...pdfStream,
          ...latin1.encode('\nendstream\nendobj\n%%EOF'),
        ];

        final file = File('${tmpDir.path}/bunnings_invoice.pdf');
        await file.writeAsBytes(pdfBytes);

        final result = await ReceiptPdfImportService.importPdfFile(
          pdfFile: file,
          vehicleId: 'v1',
        );

        expect(result.isSuccess, isTrue);
        expect(result.sha256Hash, isNotNull);
        expect(result.sha256Hash!.length, equals(64));
        expect(result.draft!.expense.amount, equals(220.0));
        expect(result.draft!.expense.gstAmount, equals(20.0));
        expect(result.draft!.expense.supplierAbn, equals('51 824 753 556'));
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });
  });
}

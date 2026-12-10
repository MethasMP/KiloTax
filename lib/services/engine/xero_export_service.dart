import 'package:intl/intl.dart';
import '../../data/models/vehicle.dart';
import '../../data/models/vehicle_expense.dart';

/// Service to generate 1-Click zero-mapping import artifacts for Xero Accounting.
///
/// Complies with Xero's official Bills to Pay CSV Import Schema:
/// *ContactName, *InvoiceNumber, *InvoiceDate, *DueDate, Total, *Description, *Quantity, *UnitAmount, *AccountCode, *TaxType
class XeroExportService {
  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd');

  /// Generates a standardized Xero Bills CSV import string.
  /// An Australian accountant can drag-and-drop this directly into:
  /// Business -> Bills to pay -> Import -> Bills
  ///
  /// Enforces ATO & Xero accounting hygiene:
  /// - Filters out deleted and vault-only (non-deductible archive) expenses
  /// - Maps each ExpenseCategory to its standard AU Xero Chart of Accounts code
  /// - Applies `BAS Excluded` (GST-Free) to Rego & Loan Interest unless explicit GST > 0
  /// - Exports the business-deductible amount (`amount * businessPercentage / 100`)
  ///   when [applyBusinessPercentage] is true (default), preventing over-claiming mixed receipts
  static String generateBillsCsv({
    required List<VehicleExpense> expenses,
    required Vehicle vehicle,
    String motorVehicleAccountCode = '489',
    String travelAccountCode = '493',
    String toolsMaterialsAccountCode = '429',
    String insuranceAccountCode = '433',
    String interestAccountCode = '473',
    String generalExpensesAccountCode = '429',
    bool applyBusinessPercentage = true,
  }) {
    final buffer = StringBuffer();

    buffer.writeln(
      '*ContactName,*InvoiceNumber,*InvoiceDate,*DueDate,Total,*Description,*Quantity,*UnitAmount,*AccountCode,*TaxType',
    );

    for (final exp in expenses) {
      if (exp.isDeleted || exp.isVaultOnly) continue;

      final merchant = (exp.supplier != null && exp.supplier!.trim().isNotEmpty)
          ? exp.supplier!.trim()
          : (exp.receiptAudit?.ocrMerchant ?? exp.category.displayName);
      final safeMerchant = _escapeCsv(merchant);

      final invoiceNum = _escapeCsv(
        exp.receiptAudit?.batchId ?? exp.clientDedupId ?? 'EXP-${exp.id}',
      );

      final dateStr = _dateFormat.format(exp.date);
      final dueDateStr = dateStr; // Immediate due date for cash expenses

      final pct = exp.businessPercentage.clamp(0.0, 100.0);
      final effectiveAmount =
          applyBusinessPercentage ? (exp.amount * (pct / 100.0)) : exp.amount;
      final totalStr = effectiveAmount.toStringAsFixed(2);
      final unitAmountStr = effectiveAmount.toStringAsFixed(2);

      final desc =
          '${exp.category.displayName} - ${vehicle.regoPlate} (${pct.toInt()}% Business)';
      final safeDesc = _escapeCsv(desc);

      final accountCode = _accountCodeForCategory(
        exp.category,
        motorVehicleAccountCode: motorVehicleAccountCode,
        travelAccountCode: travelAccountCode,
        toolsMaterialsAccountCode: toolsMaterialsAccountCode,
        insuranceAccountCode: insuranceAccountCode,
        interestAccountCode: interestAccountCode,
        generalExpensesAccountCode: generalExpensesAccountCode,
      );

      final taxType = _xeroTaxTypeForExpense(exp);

      buffer.writeln(
        '$safeMerchant,$invoiceNum,$dateStr,$dueDateStr,$totalStr,$safeDesc,1,$unitAmountStr,$accountCode,$taxType',
      );
    }

    return buffer.toString();
  }

  static String _accountCodeForCategory(
    ExpenseCategory category, {
    required String motorVehicleAccountCode,
    required String travelAccountCode,
    required String toolsMaterialsAccountCode,
    required String insuranceAccountCode,
    required String interestAccountCode,
    required String generalExpensesAccountCode,
  }) {
    switch (category) {
      case ExpenseCategory.fuel:
      case ExpenseCategory.rego:
      case ExpenseCategory.maintenanceTyres:
        return motorVehicleAccountCode;
      case ExpenseCategory.insurance:
        return insuranceAccountCode;
      case ExpenseCategory.interest:
        return interestAccountCode;
      case ExpenseCategory.tollsParking:
        return travelAccountCode;
      case ExpenseCategory.toolsMaterials:
        return toolsMaterialsAccountCode;
      case ExpenseCategory.otherBusiness:
        return generalExpensesAccountCode;
    }
  }

  /// Under Australian GST law, vehicle registration fees (non-CTP government levy)
  /// and loan interest are input-taxed / GST-free (`BAS Excluded`) unless an explicit
  /// positive GST component is recorded on the tax invoice.
  static String _xeroTaxTypeForExpense(VehicleExpense exp) {
    if (exp.gstAmount != null) {
      return exp.gstAmount! > 0 ? 'GST on Expenses' : 'BAS Excluded';
    }
    if (exp.category == ExpenseCategory.interest ||
        exp.category == ExpenseCategory.rego) {
      return 'BAS Excluded';
    }
    return exp.amount > 0 ? 'GST on Expenses' : 'BAS Excluded';
  }

  static String _escapeCsv(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }
}

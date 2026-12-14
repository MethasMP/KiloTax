import '../../data/models/vehicle_expense.dart';

class AccountingCsvExporter {
  const AccountingCsvExporter();

  static String escapeCsvField(String value) {
    final needsQuotes = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    if (!needsQuotes) return value;
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  static String _formatIsoDate(DateTime date) {
    return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  static String _formatAuDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year.toString().padLeft(4, '0')}';
  }

  static String _accountCodeFor(ExpenseCategory category) {
    switch (category) {
      case ExpenseCategory.fuel:
        return '449';
      case ExpenseCategory.rego:
      case ExpenseCategory.insurance:
      case ExpenseCategory.maintenanceTyres:
      case ExpenseCategory.interest:
        return '450';
      case ExpenseCategory.tollsParking:
        return '494';
      case ExpenseCategory.toolsMaterials:
        return '469';
      case ExpenseCategory.otherBusiness:
        return '429';
    }
  }

  static ({String xeroTaxType, String myobTaxCode, int netCents, int taxCents, int grossCents})
      _resolveLineTax({
    required double amount,
    required double? gstAmount,
    TaxCode? explicitTaxCode,
  }) {
    final grossCents = (amount * 100).round();
    final taxCents = ((gstAmount ?? 0.0) * 100).round().clamp(0, grossCents);
    final netCents = grossCents - taxCents;

    final effectiveCode = explicitTaxCode ??
        (taxCents > 0 ? TaxCode.gst : TaxCode.gstFree);

    switch (effectiveCode) {
      case TaxCode.gst:
      case TaxCode.mixed:
        return (
          xeroTaxType: 'GST on Expenses',
          myobTaxCode: 'GST',
          netCents: netCents,
          taxCents: taxCents,
          grossCents: grossCents,
        );
      case TaxCode.gstFree:
        return (
          xeroTaxType: 'GST Free Expenses',
          myobTaxCode: 'FRE',
          netCents: netCents,
          taxCents: 0,
          grossCents: grossCents,
        );
      case TaxCode.inputTaxed:
      case TaxCode.none:
        return (
          xeroTaxType: 'BAS Excluded',
          myobTaxCode: 'N-T',
          netCents: grossCents,
          taxCents: 0,
          grossCents: grossCents,
        );
    }
  }

  static List<
      ({
        String contactName,
        String invoiceNumber,
        DateTime date,
        String description,
        ExpenseCategory category,
        TaxCode? taxCode,
        double amount,
        double? gstAmount,
      })> _expandExportLines(List<VehicleExpense> expenses) {
    final lines = <({
      String contactName,
      String invoiceNumber,
      DateTime date,
      String description,
      ExpenseCategory category,
      TaxCode? taxCode,
      double amount,
      double? gstAmount,
    })>[];

    final sorted = [...expenses]..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate == 0 ? a.id.compareTo(b.id) : byDate;
      });

    for (final expense in sorted) {
      if (expense.isDeleted || expense.isVaultOnly) continue;
      if ((expense.currency ?? 'AUD').toUpperCase() != 'AUD') continue;
      final contact = (expense.supplier ?? '').trim().isEmpty
          ? 'Unknown Supplier'
          : expense.supplier!.trim();
      final invoice = (expense.invoiceNumber ?? '').trim().isEmpty
          ? expense.id
          : expense.invoiceNumber!.trim();

      if (expense.allocations.isNotEmpty) {
        if (expense.allocationError != null) continue;
        for (final alloc in expense.allocations) {
          if (alloc.purpose != AllocationPurpose.work) continue;
          lines.add((
            contactName: contact,
            invoiceNumber: invoice,
            date: expense.date,
            description: alloc.description,
            category: alloc.category ?? expense.category,
            taxCode: alloc.taxCode,
            amount: alloc.amount,
            gstAmount: alloc.gstAmount,
          ));
        }
      } else {
        final bp = expense.businessPercentage / 100.0;
        final gross = double.parse((expense.amount * bp).toStringAsFixed(2));
        final gst = expense.gstAmount == null
            ? null
            : double.parse((expense.gstAmount! * bp).toStringAsFixed(2));
        lines.add((
          contactName: contact,
          invoiceNumber: invoice,
          date: expense.date,
          description: (expense.notes ?? '').trim().isEmpty
              ? expense.category.displayName
              : expense.notes!.trim(),
          category: expense.category,
          taxCode: null,
          amount: gross,
          gstAmount: gst,
        ));
      }
    }
    return lines;
  }

  String buildXeroBillsCsv(List<VehicleExpense> expenses) {
    final buffer = StringBuffer()
      ..writeln(
          'ContactName,InvoiceNumber,InvoiceDate,DueDate,Description,Quantity,UnitAmount,AccountCode,TaxType,TaxAmount,Total');
    for (final line in _expandExportLines(expenses)) {
      final tax = _resolveLineTax(
        amount: line.amount,
        gstAmount: line.gstAmount,
        explicitTaxCode: line.taxCode,
      );
      final isoDate = _formatIsoDate(line.date);
      final row = [
        line.contactName,
        line.invoiceNumber,
        isoDate,
        isoDate,
        line.description,
        '1',
        (tax.netCents / 100.0).toStringAsFixed(2),
        _accountCodeFor(line.category),
        tax.xeroTaxType,
        (tax.taxCents / 100.0).toStringAsFixed(2),
        (tax.grossCents / 100.0).toStringAsFixed(2),
      ].map(escapeCsvField).join(',');
      buffer.writeln(row);
    }
    return buffer.toString();
  }

  String buildMyobPurchasesCsv(List<VehicleExpense> expenses) {
    final buffer = StringBuffer()
      ..writeln(
          'Supplier Name,Purchase Date,Supplier Invoice #,Description,Account #,Amount,Tax Code,Tax Amount,Total');
    for (final line in _expandExportLines(expenses)) {
      final tax = _resolveLineTax(
        amount: line.amount,
        gstAmount: line.gstAmount,
        explicitTaxCode: line.taxCode,
      );
      final row = [
        line.contactName,
        _formatAuDate(line.date),
        line.invoiceNumber,
        line.description,
        _accountCodeFor(line.category),
        (tax.netCents / 100.0).toStringAsFixed(2),
        tax.myobTaxCode,
        (tax.taxCents / 100.0).toStringAsFixed(2),
        (tax.grossCents / 100.0).toStringAsFixed(2),
      ].map(escapeCsvField).join(',');
      buffer.writeln(row);
    }
    return buffer.toString();
  }
}

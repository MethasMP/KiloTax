import '../../data/models/supplier_rule.dart';
import '../../data/models/vehicle_expense.dart';

class SupplierRuleService {
  const SupplierRuleService();

  static String? normalizeAbn(String? rawAbn) {
    if (rawAbn == null) return null;
    final digits = rawAbn.replaceAll(RegExp(r'\D'), '');
    return digits.length == 11 ? digits : null;
  }

  static String normalizeSupplier(String rawSupplier) {
    return rawSupplier
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Priority 1: exact normalized 11-digit ABN match.
  /// Priority 2: case-insensitive supplier pattern match (longest pattern wins).
  SupplierRule? matchRule({
    required List<SupplierRule> rules,
    String? supplierAbn,
    String? supplierName,
  }) {
    if (rules.isEmpty) return null;

    final normalizedAbn = normalizeAbn(supplierAbn);
    if (normalizedAbn != null) {
      for (final rule in rules) {
        if (normalizeAbn(rule.abn) == normalizedAbn) {
          return rule;
        }
      }
    }

    final normalizedName =
        supplierName == null ? '' : normalizeSupplier(supplierName);
    if (normalizedName.isEmpty) return null;

    SupplierRule? bestMatch;
    var bestLength = -1;
    for (final rule in rules) {
      final pattern = normalizeSupplier(rule.matchPattern);
      if (pattern.isEmpty) continue;
      if (normalizedName.contains(pattern) && pattern.length > bestLength) {
        bestMatch = rule;
        bestLength = pattern.length;
      }
    }
    return bestMatch;
  }

  /// Creates or updates a supplier rule from a user override (1-tap rule persistence).
  List<SupplierRule> upsertRuleFromUserOverride({
    required List<SupplierRule> existingRules,
    String? supplierAbn,
    required String supplierName,
    required ExpenseCategory category,
    required ExpenseScope scope,
    required TaxCode taxCode,
    double businessPercentage = 100.0,
    DateTime? now,
    String Function()? idGenerator,
  }) {
    final timestamp = (now ?? DateTime.now()).toUtc();
    final normalizedAbn = normalizeAbn(supplierAbn);
    final normalizedPattern = normalizeSupplier(supplierName);
    if (normalizedPattern.isEmpty && normalizedAbn == null) {
      return List<SupplierRule>.from(existingRules);
    }

    final effectivePattern =
        normalizedPattern.isNotEmpty ? normalizedPattern : normalizedAbn!;
    final updated = List<SupplierRule>.from(existingRules);

    var matchIndex = -1;
    if (normalizedAbn != null) {
      matchIndex =
          updated.indexWhere((r) => normalizeAbn(r.abn) == normalizedAbn);
    }
    if (matchIndex == -1) {
      matchIndex = updated.indexWhere(
          (r) => normalizeSupplier(r.matchPattern) == effectivePattern);
    }

    if (matchIndex >= 0) {
      final existing = updated[matchIndex];
      updated[matchIndex] = existing.copyWith(
        abn: normalizedAbn ?? existing.abn,
        matchPattern: effectivePattern,
        defaultCategory: category,
        defaultScope: scope,
        defaultTaxCode: taxCode,
        defaultBusinessPercentage: businessPercentage,
        hitCount: existing.hitCount + 1,
        updatedAt: timestamp,
      );
      return updated;
    }

    final newId = idGenerator != null
        ? idGenerator()
        : 'rule_${timestamp.microsecondsSinceEpoch}';
    updated.add(SupplierRule(
      id: newId,
      abn: normalizedAbn,
      matchPattern: effectivePattern,
      defaultCategory: category,
      defaultScope: scope,
      defaultTaxCode: taxCode,
      defaultBusinessPercentage: businessPercentage,
      hitCount: 1,
      createdAt: timestamp,
      updatedAt: timestamp,
    ));
    return updated;
  }
}

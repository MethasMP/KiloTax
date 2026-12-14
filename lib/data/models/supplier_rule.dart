import 'vehicle_expense.dart';

class SupplierRule {
  final String id;
  final String? abn;
  final String matchPattern;
  final ExpenseCategory defaultCategory;
  final ExpenseScope defaultScope;
  final TaxCode defaultTaxCode;
  final double defaultBusinessPercentage;
  final int hitCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SupplierRule({
    required this.id,
    this.abn,
    required this.matchPattern,
    required this.defaultCategory,
    this.defaultScope = ExpenseScope.business,
    this.defaultTaxCode = TaxCode.gst,
    this.defaultBusinessPercentage = 100.0,
    this.hitCount = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  SupplierRule copyWith({
    String? id,
    String? abn,
    bool clearAbn = false,
    String? matchPattern,
    ExpenseCategory? defaultCategory,
    ExpenseScope? defaultScope,
    TaxCode? defaultTaxCode,
    double? defaultBusinessPercentage,
    int? hitCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SupplierRule(
      id: id ?? this.id,
      abn: clearAbn ? null : (abn ?? this.abn),
      matchPattern: matchPattern ?? this.matchPattern,
      defaultCategory: defaultCategory ?? this.defaultCategory,
      defaultScope: defaultScope ?? this.defaultScope,
      defaultTaxCode: defaultTaxCode ?? this.defaultTaxCode,
      defaultBusinessPercentage:
          (defaultBusinessPercentage ?? this.defaultBusinessPercentage)
              .clamp(0.0, 100.0),
      hitCount: hitCount ?? this.hitCount,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'abn': abn,
        'matchPattern': matchPattern,
        'defaultCategory': defaultCategory.name,
        'defaultScope': defaultScope.name,
        'defaultTaxCode': defaultTaxCode.dbValue,
        'defaultBusinessPercentage': defaultBusinessPercentage,
        'hitCount': hitCount,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory SupplierRule.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toUtc();
    return SupplierRule(
      id: json['id'] as String,
      abn: json['abn'] as String?,
      matchPattern:
          (json['matchPattern'] ?? json['match_pattern'] ?? '') as String,
      defaultCategory: ExpenseCategory.values.firstWhere(
        (c) =>
            c.name == (json['defaultCategory'] ?? json['default_category']),
        orElse: () => ExpenseCategory.otherBusiness,
      ),
      defaultScope: ExpenseScope.values.firstWhere(
        (s) => s.name == (json['defaultScope'] ?? json['default_scope']),
        orElse: () => ExpenseScope.business,
      ),
      defaultTaxCode: TaxCode.fromDbValue(
            (json['defaultTaxCode'] ?? json['default_tax_code']) as String?,
          ) ??
          TaxCode.gst,
      defaultBusinessPercentage: ((json['defaultBusinessPercentage'] ??
                  json['default_business_percentage']) as num?)
              ?.toDouble() ??
          100.0,
      hitCount: (json['hitCount'] ?? json['hit_count']) as int? ?? 0,
      createdAt: DateTime.tryParse(
              (json['createdAt'] ?? json['created_at']) as String? ?? '') ??
          now,
      updatedAt: DateTime.tryParse(
              (json['updatedAt'] ?? json['updated_at']) as String? ?? '') ??
          now,
    );
  }
}

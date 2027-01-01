/// Versioned ATO Tax Legislation Rules (Income Year Aligned)
/// Prevents hardcoding tax rates and allows historical audit reproducibility
class AtoTaxRule {
  final String financialYear; // e.g. '2026-27'
  final double centsPerKmRate; // 91 cents
  final double centsPerKmMaxKm; // 5,000 km
  final double carDepreciationLimit; // ,674
  final int logbookMinWeeks; // 12 weeks
  final int logbookValidityYears; // 5 years
  final String? legislativeRef;
  final String? sourceUrl;
  final String? carLimitLegislativeRef;
  final String? carLimitSourceUrl;

  const AtoTaxRule({
    required this.financialYear,
    required this.centsPerKmRate,
    required this.centsPerKmMaxKm,
    required this.carDepreciationLimit,
    this.logbookMinWeeks = 12,
    this.logbookValidityYears = 5,
    this.legislativeRef,
    this.sourceUrl,
    this.carLimitLegislativeRef,
    this.carLimitSourceUrl,
  });

  /// A missing income-year rule can scope records but cannot substantiate a claim.
  bool get isVerified =>
      centsPerKmRate > 0 && centsPerKmMaxKm > 0 && carDepreciationLimit > 0;

  double get maxCentsPerKmClaim => centsPerKmRate * centsPerKmMaxKm;

  Map<String, dynamic> toJson() {
    return {
      'financialYear': financialYear,
      'centsPerKmRate': centsPerKmRate,
      'centsPerKmMaxKm': centsPerKmMaxKm,
      'carDepreciationLimit': carDepreciationLimit,
      'logbookMinWeeks': logbookMinWeeks,
      'logbookValidityYears': logbookValidityYears,
      'legislativeRef': legislativeRef,
      'sourceUrl': sourceUrl,
      if (carLimitLegislativeRef != null)
        'carLimitLegislativeRef': carLimitLegislativeRef,
      if (carLimitSourceUrl != null) 'carLimitSourceUrl': carLimitSourceUrl,
    };
  }

  factory AtoTaxRule.fromJson(Map<String, dynamic> json) {
    return AtoTaxRule(
      financialYear: (json['financialYear'] ??
          json['financial_year'] ??
          '2026-27') as String,
      centsPerKmRate:
          ((json['centsPerKmRate'] ?? json['cents_per_km_rate'] ?? 0.91) as num)
              .toDouble(),
      centsPerKmMaxKm: ((json['centsPerKmMaxKm'] ??
              json['cents_per_km_max_km'] ??
              5000.0) as num)
          .toDouble(),
      carDepreciationLimit: ((json['carDepreciationLimit'] ??
              json['car_depreciation_limit'] ??
              69674.0) as num)
          .toDouble(),
      logbookMinWeeks:
          ((json['logbookMinWeeks'] ?? json['logbook_min_weeks'] ?? 12) as num)
              .toInt(),
      logbookValidityYears: ((json['logbookValidityYears'] ??
              json['logbook_validity_years'] ??
              5) as num)
          .toInt(),
      legislativeRef:
          (json['legislativeRef'] ?? json['legislative_ref']) as String?,
      sourceUrl: (json['sourceUrl'] ?? json['source_url']) as String?,
      carLimitLegislativeRef: json['carLimitLegislativeRef'] as String?,
      carLimitSourceUrl: json['carLimitSourceUrl'] as String?,
    );
  }
}

class AppConstants {
  static const String appTitle = 'KiloClaim';

  // Active ATO Tax Year: 2026-27
  static const AtoTaxRule activeTaxRule = AtoTaxRule(
    financialYear: '2026-27',
    centsPerKmRate: 0.91,
    centsPerKmMaxKm: 5000.0,
    carDepreciationLimit: 69883.0,
    legislativeRef: 'ITAA 1997 s.28-25 / F2026L00785',
    sourceUrl: 'https://www.legislation.gov.au/F2026L00785',
    carLimitLegislativeRef: 'ITAA 1997 s.40-230',
    carLimitSourceUrl:
        'https://www.ato.gov.au/businesses-and-organisations/small-business-newsroom/car-thresholds-from-1-july',
  );

  static double get centsPerKmRate2026 => activeTaxRule.centsPerKmRate;
  static double get centsPerKmCapKm => activeTaxRule.centsPerKmMaxKm;
  static double get maxCentsPerKmClaim => activeTaxRule.maxCentsPerKmClaim;
  static int get statutoryLogbookWeeks => activeTaxRule.logbookMinWeeks;
  static int get statutoryLogbookDays => activeTaxRule.logbookMinWeeks * 7;

  // Supabase Cloud Vault Config (Project: KiloClaim)
  static const String supabaseUrl = 'https://mwtxfdqcyalsohruzmps.supabase.co';
  static const String supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im13dHhmZHFjeWFsc29ocnV6bXBzIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODg2ODIzNDYsImV4cCI6MjEwNDI1ODM0Nn0.OLMf4bsr1kgnzDieaf4q3dYTpZGsp01bYepfXpDwNKs';
  static const String googleWebClientId =
      '186185970853-jfclnteqdk1isnbg6k7fhr1p8i638lf3.apps.googleusercontent.com';
  static const String googleIosClientId =
      '186185970853-lonc1tc0iokhucjd046che8gq3q8mqj1.apps.googleusercontent.com';
  static const String googleAndroidClientId =
      '186185970853-cg07rohjdv3jk14882pe8k0mu4cjbcpi.apps.googleusercontent.com';
  static const String receiptStorageBucket = 'receipts';

  // Legal & Compliance URLs (Public Hosted Portal)
  static const String privacyPolicyUrl =
      'https://methasmp.github.io/KiloClaim/legal/#privacy';
  static const String termsOfServiceUrl =
      'https://methasmp.github.io/KiloClaim/legal/#terms';
  static const String supportUrl =
      'https://methasmp.github.io/KiloClaim/legal/#support';
}

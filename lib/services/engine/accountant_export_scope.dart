import '../../core/constants/app_constants.dart';
import '../../state/app_state.dart';

/// Exact-year settings for report generation; never substitutes this year's
/// rate for an unavailable historical year or changes the active app scope.
class AccountantExportScope {
  static String normalizeYear(String year) => year.replaceAll('–', '-');

  static Future<Map<String, AtoTaxRule>> loadRules(AppState state) async {
    // Never independently parse an unvalidated asset or accept a raw cache.
    await state.taxRuleService.init();
    final rules = <String, AtoTaxRule>{
      for (final entry in state.taxRuleService.rulesByYear.entries)
        if (entry.value.isVerified) normalizeYear(entry.key): entry.value,
    };
    return rules;
  }
}

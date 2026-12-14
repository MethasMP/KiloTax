import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Navigation & tab performance architecture policy', () {
    test(
      'MainScaffoldScreen, EvidenceHomeScreen, and EvidenceExpensesScreen never call context.watch<AppState>()',
      () {
        final forbiddenFiles = [
          'lib/ui/screens/home/main_scaffold_screen.dart',
          'lib/ui/screens/dashboard/evidence_home_screen.dart',
          'lib/ui/screens/expenses/evidence_expenses_screen.dart',
        ];
        final watchPattern = RegExp(r'context\.watch<\s*AppState\s*>');

        for (final path in forbiddenFiles) {
          final content = File(path).readAsStringSync();
          expect(
            watchPattern.hasMatch(content),
            isFalse,
            reason:
                '$path must use context.select<AppState, ...>() instead of context.watch<AppState>() to avoid rebuild storms.',
          );
        }
      },
    );

    test(
      'MainScaffoldScreen isolates tabs with lazy mounting, RepaintBoundary, and AnimatedOpacity',
      () {
        final content =
            File('lib/ui/screens/home/main_scaffold_screen.dart')
                .readAsStringSync();
        expect(content.contains('_visitedTabs'), isTrue);
        expect(content.contains('RepaintBoundary'), isTrue);
        expect(content.contains('AnimatedOpacity'), isTrue);
      },
    );

    test(
      'Tax rules use TaxRuleService as single source of truth and baseline JSON has no year gaps',
      () {
        final scopeContent =
            File('lib/services/engine/accountant_export_scope.dart')
                .readAsStringSync();
        expect(
          scopeContent.contains('taxRuleService.rulesByYear'),
          isTrue,
          reason:
              'AccountantExportScope.loadRules must include TaxRuleService.rulesByYear (Supabase + local cache).',
        );

        final baseline = jsonDecode(
          File('assets/data/ato_rates_baseline.json').readAsStringSync(),
        ) as List<dynamic>;
        final years = baseline
            .whereType<Map<String, dynamic>>()
            .map((row) => row['startYear'] as int)
            .toSet();
        for (var year = 2020; year <= 2026; year++) {
          expect(
            years.contains(year),
            isTrue,
            reason:
                'assets/data/ato_rates_baseline.json is missing startYear $year.',
          );
        }
      },
    );
  });
}

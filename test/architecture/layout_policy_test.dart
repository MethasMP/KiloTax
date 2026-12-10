import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  List<File> dartFilesIn(String root) {
    final dir = Directory(root);
    expect(dir.existsSync(), isTrue, reason: 'Missing directory $root');
    return dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
  }

  String normalize(String path) => path.replaceAll('\\', '/');

  group('Cross-device responsive layout policy', () {
    test(
      'no file in lib/ui/ uses MediaQuery.sizeOf or MediaQuery.of(context).size outside allowlisted sheet fractions',
      () {
        const sheetFractionAllowlist = <String>{};
        final windowSizePattern = RegExp(
          r'MediaQuery\.(sizeOf|of)\s*\([^)]*\)(\.size)?\.(height|width)',
        );
        final thresholdComparisonPattern = RegExp(
          r'MediaQuery\.(sizeOf|of)\s*\([^)]*\)(\.size)?\.(height|width)\s*(<=|>=|<|>)',
        );

        final violations = <String>[];
        for (final file in dartFilesIn('lib/ui')) {
          final path = normalize(file.path);
          final content = file.readAsStringSync();
          if (thresholdComparisonPattern.hasMatch(content)) {
            violations.add(
              '$path compares window MediaQuery size against a threshold; '
              'use LayoutBuilder + ViewportBudget instead.',
            );
            continue;
          }
          if (!sheetFractionAllowlist.contains(path) &&
              windowSizePattern.hasMatch(content)) {
            violations.add(
              '$path reads window MediaQuery size; '
              'use LayoutBuilder + ViewportBudget instead.',
            );
          }
        }

        expect(
          violations,
          isEmpty,
          reason: violations.join('\n'),
        );
      },
    );

    test(
      'no file in lib/ui/ reads MediaQuery.textScalerOf directly (use AppTextScale or ViewportBudget)',
      () {
        final pattern = RegExp(r'\btextScalerOf\s*\(');
        final violations = <String>[];

        for (final file in dartFilesIn('lib/ui')) {
          final path = normalize(file.path);
          final content = file.readAsStringSync();
          if (pattern.hasMatch(content)) {
            violations.add(
              '$path calls textScalerOf directly; '
              'use AppTextScale.isAccessibility / AppTextScale.bodyScale / ViewportBudget instead.',
            );
          }
        }

        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test(
      'no CustomPainter in lib/ui/ uses non-uniform two-argument canvas.scale(sx, sy) outside allowlist',
      () {
        const allowlist = <String>{
          'lib/ui/widgets/folio_assembly_mark.dart',
        };
        final nonUniformScale = RegExp(r'\bcanvas\.scale\s*\([^,)]+,[^)]+\)');
        final violations = <String>[];

        for (final file in dartFilesIn('lib/ui')) {
          final path = normalize(file.path);
          if (allowlist.contains(path)) continue;
          final content = file.readAsStringSync();
          if (nonUniformScale.hasMatch(content)) {
            violations.add(
              '$path calls two-argument canvas.scale(sx, sy); '
              'use uniform scaling or derive geometry from Size so circles do not distort.',
            );
          }
        }

        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test(
      'migrated onboarding and sign-in screens contain zero raw fontSize literals and lib/ui/ does not exceed ratchet',
      () {
        final rawFontSize = RegExp(r'\bfontSize\s*:');
        const zeroFontSizePaths = <String>[
          'lib/ui/screens/onboarding/',
          'lib/ui/screens/auth/sign_in_screen.dart',
        ];
        const maxGlobalRawFontSizes = 0;

        final zeroPathViolations = <String>[];
        var totalRawFontSizes = 0;

        for (final file in dartFilesIn('lib/ui')) {
          final path = normalize(file.path);
          final matches = rawFontSize.allMatches(file.readAsStringSync()).length;
          totalRawFontSizes += matches;

          if (matches > 0 &&
              zeroFontSizePaths.any((prefix) => path.startsWith(prefix))) {
            zeroPathViolations.add(
              '$path has $matches raw fontSize: literal(s); use AppType tokens instead.',
            );
          }
        }

        expect(
          zeroPathViolations,
          isEmpty,
          reason: zeroPathViolations.join('\n'),
        );
        expect(
          totalRawFontSizes,
          lessThanOrEqualTo(maxGlobalRawFontSizes),
          reason: 'Raw fontSize: count in lib/ui/ regressed to $totalRawFontSizes '
              '(ratchet ceiling is $maxGlobalRawFontSizes). Use AppType tokens.',
        );
      },
    );

    test(
      'core onboarding and auth screens use AdaptiveActionPage and main.dart enforces edge-to-edge + AppTextScale.clamp',
      () {
        final mainContent = File('lib/main.dart').readAsStringSync();
        expect(mainContent, contains('SystemUiMode.edgeToEdge'));
        expect(mainContent, contains('AppTextScale.clamp'));

        const adaptiveActionScreens = <String>[
          'lib/ui/screens/onboarding/onboarding_slides_screen.dart',
          'lib/ui/screens/auth/sign_in_screen.dart',
          'lib/ui/screens/onboarding/widgets/permission_preprompt_screen.dart',
          'lib/ui/screens/vehicle/vehicle_setup_flow.dart',
          'lib/ui/screens/tax/tax_summary_screen.dart',
          'lib/ui/screens/tax/pre_flight_review_screen.dart',
          'lib/ui/screens/trips/weekly_swipe_review_screen.dart',
          'lib/ui/screens/expenses/evidence_expenses_screen.dart',
        ];
        for (final path in adaptiveActionScreens) {
          final content = File(path).readAsStringSync();
          expect(
            content,
            contains('AdaptiveActionPage'),
            reason: '$path must use AdaptiveActionPage for sticky-CTA overflow safety.',
          );
        }
      },
    );

    test(
      'Android v28 and v31 styles configure shortEdges display cutout mode',
      () {
        const styleFiles = <String>[
          'android/app/src/main/res/values-v28/styles.xml',
          'android/app/src/main/res/values-night-v28/styles.xml',
          'android/app/src/main/res/values-v31/styles.xml',
          'android/app/src/main/res/values-night-v31/styles.xml',
        ];
        for (final path in styleFiles) {
          final file = File(path);
          expect(file.existsSync(), isTrue, reason: 'Missing $path');
          final content = file.readAsStringSync();
          expect(
            content,
            contains('android:windowLayoutInDisplayCutoutMode'),
            reason: '$path must declare android:windowLayoutInDisplayCutoutMode.',
          );
          expect(
            content,
            contains('shortEdges'),
            reason: '$path must set display cutout mode to shortEdges.',
          );
        }
      },
    );
  });
}

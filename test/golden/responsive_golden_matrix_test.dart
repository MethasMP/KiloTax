import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/core/theme/app_color.dart';
import 'package:kiloclaim/core/theme/app_icons.dart';
import 'package:kiloclaim/core/theme/app_space.dart';
import 'package:kiloclaim/core/theme/app_typography.dart';
import 'package:kiloclaim/ui/screens/onboarding/onboarding_slides_screen.dart';
import 'package:kiloclaim/ui/widgets/adaptive_row.dart';
import 'package:kiloclaim/ui/widgets/layout/adaptive_action_page.dart';
import 'package:kiloclaim/ui/widgets/tactile_primary_button.dart';

import '../helpers/device_matrix_harness.dart';
import '../helpers/golden_matrix_harness.dart';

void main() {
  group('Responsive Golden Matrix Suite', () {
    test('TolerantGoldenFileComparator defaults to 0.5% precision tolerance', () {
      final comparator = TolerantGoldenFileComparator(
        Uri.parse('test/golden/responsive_golden_matrix_test.dart'),
      );
      expect(comparator.precisionTolerance, closeTo(0.005, 1e-9));
      expect(
        () => TolerantGoldenFileComparator(
          Uri.parse('test/golden/responsive_golden_matrix_test.dart'),
          precisionTolerance: -0.01,
        ),
        throwsAssertionError,
      );
      expect(
        () => TolerantGoldenFileComparator(
          Uri.parse('test/golden/responsive_golden_matrix_test.dart'),
          precisionTolerance: 1.5,
        ),
        throwsAssertionError,
      );
    });

    testWidgets(
      'AdaptiveActionPage renders sticky CTA, scrollable body, and overflow affordance',
      (tester) async {
        await pumpResponsiveGoldenMatrix(
          tester,
          name: 'adaptive_action_page',
          build: (_) => const _AdaptiveActionPageFixture(),
          onProfilePumped: (profile) async {
            expect(
              find.widgetWithText(FilledButton, 'Export FY26 Evidence Pack'),
              findsOneWidget,
              reason: profile.id,
            );
            if (profile == kGoldenCompactProfile ||
                profile == kGoldenAccessibilityProfile) {
              expect(
                find.byKey(kAdaptiveScrollBottomAffordanceKey),
                findsOneWidget,
                reason:
                    '[${profile.id}] Overflowing AdaptiveActionPage must show bottom scroll affordance',
              );
            }
          },
        );
      },
    );

    testWidgets(
      'OnboardingSlidesScreen renders deterministically across compact, 2.0x, and foldable',
      (tester) async {
        await pumpResponsiveGoldenMatrix(
          tester,
          name: 'onboarding_slides_screen',
          build: (_) => OnboardingSlidesScreen(onComplete: () {}),
          onProfilePumped: (profile) async {
            expect(
              find.widgetWithText(FilledButton, 'Get started'),
              findsOneWidget,
              reason: profile.id,
            );
            expect(
              find.text('Richmond kitchen fit-out'),
              findsOneWidget,
              reason: profile.id,
            );
          },
        );
      },
    );

    testWidgets(
      'TactilePrimaryButton and AdaptiveRow reflow vertically at 2.0x accessibility scale',
      (tester) async {
        await pumpResponsiveGoldenMatrix(
          tester,
          name: 'tactile_button_adaptive_row',
          build: (_) => const _TactileButtonAndAdaptiveRowFixture(),
          onProfilePumped: (profile) async {
            final rowFinder = find.byKey(const ValueKey<String>('evidence-row'));
            expect(rowFinder, findsOneWidget, reason: profile.id);
            if (profile == kGoldenAccessibilityProfile) {
              expect(
                find.descendant(of: rowFinder, matching: find.byType(Wrap)),
                findsOneWidget,
                reason:
                    '[${profile.id}] AdaptiveRow must reflow into Wrap at 2.0x text scale on narrow widths',
              );
            } else {
              expect(
                find.descendant(of: rowFinder, matching: find.byType(Row)),
                findsAtLeastNWidgets(1),
                reason:
                    '[${profile.id}] AdaptiveRow must stay horizontal at 1.0x text scale',
              );
            }
          },
        );
      },
    );
  });
}

class _AdaptiveActionPageFixture extends StatelessWidget {
  const _AdaptiveActionPageFixture();

  static const List<({String title, String subtitle, String amount})> _items = [
    (
      title: 'Richmond kitchen fit-out',
      subtitle: '24.6 km · Bunnings Hawthorn docket linked',
      amount: r'$86.40',
    ),
    (
      title: 'South Yarra switchboard upgrade',
      subtitle: '18.2 km · Reece Electrical invoice verified',
      amount: r'$142.80',
    ),
    (
      title: 'Carlton terrace rewire',
      subtitle: '11.4 km · Fuel receipt matched to route',
      amount: r'$64.20',
    ),
    (
      title: 'Fitzroy workshop restock',
      subtitle: '9.8 km · Trade supplies receipt attached',
      amount: r'$119.50',
    ),
    (
      title: 'Collingwood site inspection',
      subtitle: '14.1 km · Odometer baseline corroborated',
      amount: r'$52.00',
    ),
    (
      title: 'Prahran emergency callout',
      subtitle: '22.3 km · After-hours materials linked',
      amount: r'$198.90',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return AdaptiveActionPage(
      centerWhenFits: false,
      bottomAction: TactilePrimaryButton(
        label: 'Export FY26 Evidence Pack',
        baseColor: AppColor.brand,
        trailingIcon: AppIcons.forward,
        onPressed: () {},
      ),
      bodyBuilder: (context, budget) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(S.xl, S.lg, S.xl, S.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'ATO AUDIT READINESS',
                style: AppType.eyebrow.copyWith(color: AppColor.brand),
              ),
              const SizedBox(height: S.xs),
              const Text(
                'Ready to send to your tax agent',
                style: AppType.title,
              ),
              const SizedBox(height: S.sm),
              Text(
                'Every linked trip and receipt is corroborated against your logbook period.',
                style: AppType.body.copyWith(color: AppColor.inkMuted),
              ),
              const SizedBox(height: S.lg),
              for (var i = 0; i < _items.length; i++) ...[
                if (i > 0) const SizedBox(height: S.md),
                _EvidenceItemCard(
                  title: _items[i].title,
                  subtitle: _items[i].subtitle,
                  amount: _items[i].amount,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _EvidenceItemCard extends StatelessWidget {
  const _EvidenceItemCard({
    required this.title,
    required this.subtitle,
    required this.amount,
  });

  final String title;
  final String subtitle;
  final String amount;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColor.surface,
        borderRadius: R.cardR,
        border: Border.all(color: AppColor.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(S.lg),
        child: AdaptiveRow(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppType.cardTitle),
                  const SizedBox(height: S.xs),
                  Text(subtitle, style: AppType.secondary),
                ],
              ),
            ),
            const SizedBox(width: S.md),
            Text(amount, style: AppType.cardNumeric),
          ],
        ),
      ),
    );
  }
}

class _TactileButtonAndAdaptiveRowFixture extends StatelessWidget {
  const _TactileButtonAndAdaptiveRowFixture();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.canvas,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(S.xl),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'CONTROLS & ACCESSIBILITY REFLOW',
                    style: AppType.eyebrow,
                  ),
                  const SizedBox(height: S.xs),
                  const Text(
                    'Buttons and AdaptiveRow',
                    style: AppType.titleSmall,
                  ),
                  const SizedBox(height: S.lg),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColor.surface,
                      borderRadius: R.cardR,
                      border: Border.all(color: AppColor.hairline),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(S.lg),
                      child: AdaptiveRow(
                        key: const ValueKey<String>('evidence-row'),
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: const [
                                Text(
                                  'Bunnings Hawthorn trade supply',
                                  style: AppType.cardTitle,
                                ),
                                SizedBox(height: S.xs),
                                Text(
                                  'Linked to Richmond kitchen fit-out · 24.6 km',
                                  style: AppType.secondary,
                                ),
                              ],
                            ),
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppColor.positiveTint,
                              borderRadius: R.chipR,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: S.sm,
                                vertical: S.xs,
                              ),
                              child: Text(
                                'ATO-ready',
                                style: AppType.navLabel.copyWith(
                                  color: AppColor.positive,
                                ),
                              ),
                            ),
                          ),
                          const Text(r'$142.80', style: AppType.cardNumeric),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: S.xl),
                  TactilePrimaryButton(
                    label: 'Approve & lock evidence pack',
                    baseColor: AppColor.brand,
                    trailingIcon: AppIcons.forward,
                    onPressed: () {},
                  ),
                  const SizedBox(height: S.md),
                  TactilePrimaryButton(
                    label: 'Attach paper docket',
                    leadingIcon: AppIcons.camera,
                    isSecondary: true,
                    onPressed: () {},
                  ),
                  const SizedBox(height: S.md),
                  const TactilePrimaryButton(
                    label: 'Awaiting odometer photo',
                    onPressed: null,
                  ),
                  const SizedBox(height: S.xl),
                  AdaptiveRow(
                    key: const ValueKey<String>('dual-action-row'),
                    children: [
                      Expanded(
                        child: TactilePrimaryButton(
                          label: 'Review later',
                          isSecondary: true,
                          onPressed: () {},
                        ),
                      ),
                      const SizedBox(width: S.md),
                      Expanded(
                        child: TactilePrimaryButton(
                          label: 'Confirm trip',
                          baseColor: AppColor.brand,
                          onPressed: () {},
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

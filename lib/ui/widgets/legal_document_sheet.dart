import 'package:flutter/material.dart';
import '../../core/theme/app_color.dart';
import '../../core/theme/app_typography.dart';
import 'app_bottom_sheet.dart';
import 'preferences_panel.dart';

enum LegalTab { privacy, terms }

class LegalDocumentSheet extends StatefulWidget {
  final LegalTab initialTab;

  const LegalDocumentSheet({
    super.key,
    this.initialTab = LegalTab.privacy,
  });

  static void show(BuildContext context,
      {LegalTab initialTab = LegalTab.privacy}) {
    AppBottomSheet.show(
      context,
      backgroundColor: AppColor.canvas,
      builder: (ctx) => LegalDocumentSheet(initialTab: initialTab),
    );
  }

  @override
  State<LegalDocumentSheet> createState() => _LegalDocumentSheetState();
}

class _LegalDocumentSheetState extends State<LegalDocumentSheet> {
  late LegalTab _currentTab;

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab;
  }

  @override
  Widget build(BuildContext context) {
    return PreferencesPanel(
        title: 'Privacy & terms',
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final tab in LegalTab.values)
              ChoiceChip(
                  showCheckmark: false,
                  selectedColor: AppColor.surfaceNavy,
                  backgroundColor: AppColor.surface,
                  side: BorderSide.none,
                  labelStyle: AppType.cardTitle.copyWith(
                      color: tab == _currentTab ? Colors.white : AppColor.ink),
                  label: Text(tab == LegalTab.privacy
                      ? 'Privacy Policy'
                      : 'Terms of Service'),
                  selected: tab == _currentTab,
                  onSelected: (_) => setState(() => _currentTab = tab)),
          ]),
          const SizedBox(height: 16),
          PreferenceGroup(padding: const EdgeInsets.all(16), children: [
            _currentTab == LegalTab.privacy
                ? _buildPrivacyPolicyContent()
                : _buildTermsOfServiceContent()
          ]),
        ]));
  }

  Widget _buildPrivacyPolicyContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'KiloClaim Privacy Policy',
          style: AppType.titleSmall.copyWith(letterSpacing: -0.4),
        ),
        const SizedBox(height: 4),
        const Text(
          'Effective Date: September 2026',
          style: AppType.secondary,
        ),
        const SizedBox(height: 20),
        const _LegalSection(
          title: '1. Overview & Compliance Framework',
          content:
              'KiloClaim ("we", "us", or "our") respects your fundamental right to privacy. We handle your personal and telemetry information in strict compliance with the Australian Privacy Principles (APPs) set out in the Privacy Act 1988 (Cth), Apple App Store Review Guidelines (Section 5.1.1), and Google Play User Data & Location Policies.',
        ),
        const _LegalSection(
          title:
              '2. Location & Background Tracking Disclosures (Google Play & Apple Compliant)',
          content:
              'To automatically detect business trips and generate Australian Taxation Office (ATO) compliant vehicle logbooks, KiloClaim accesses your device\'s precise location (GPS) and physical activity/motion sensors.\n\n'
              '• Prominent Disclosure: KiloClaim collects location data to calculate trip distances, start/end locations, and route logs even when the app is closed or not in use, strictly for automated trip detection.\n'
              '• Absolute Purpose Limitation: Location data is exclusively used for your mileage logbook deductions and is never shared, rented, or sold to third-party advertisers, data brokers, or insurance companies.\n'
              '• Full User Control: Automated background trip detection can be paused or disabled at any time in the app settings, allowing purely manual trip entry.',
        ),
        const _LegalSection(
          title: '3. Financial Receipts & Expenses Data',
          content:
              'When you capture fuel receipts, vehicle maintenance invoices, or work-related expenses:\n\n'
              '• OCR receipt text parsing occurs through isolated, sandboxed cloud processors.\n'
              '• Receipts and tax invoices are encrypted in transit (TLS 1.3) and at rest (AES-256) within your dedicated account vault.',
        ),
        const _LegalSection(
          title: '4. Data Retention & ATO 5-Year Requirement',
          content:
              'Under ATO taxation rules, business vehicle logbooks and deduction evidence must be retained for 5 years. KiloClaim stores your finalized tax logs in your secure cloud vault to preserve your audit defense trail. You retain full ownership to export your records at any time.',
        ),
        const _LegalSection(
          title:
              '5. Account Deletion & Complete Data Purge (Apple 5.1.1(v) Compliant)',
          content:
              'In accordance with Apple App Store Guideline 5.1.1(v) and Google Play account deletion mandates, you have the unconditional right to delete your account and all associated data directly within the app.\n\n'
              'To delete your account: Navigate to Account Settings → tap "Delete Account & All Data".\n\n'
              'Upon confirmation, all personal information, GPS routes, trip logs, scanned receipts, and cloud backups are permanently and irrevocably deleted from our live servers and databases within 30 days.',
        ),
        const _LegalSection(
          title: '6. Privacy Inquiries & Contact',
          content:
              'If you have questions regarding this Privacy Policy or wish to exercise your privacy rights, contact our Data Protection Officer at methaspak@gmail.com.',
        ),
      ],
    );
  }

  Widget _buildTermsOfServiceContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'KiloClaim Terms of Service',
          style: AppType.titleSmall.copyWith(letterSpacing: -0.4),
        ),
        const SizedBox(height: 4),
        const Text(
          'Effective Date: September 2026',
          style: AppType.secondary,
        ),
        const SizedBox(height: 20),
        const _LegalSection(
          title: '1. Tax & Legal Advice Disclaimer',
          content:
              'KiloClaim is a mileage tracking and record-keeping software tool designed to assist Australian sole traders, tradies, and businesses in maintaining records in line with ATO guidelines. KiloClaim is NOT a Registered Tax Agent with the Tax Practitioners Board (TPB) or a financial advisory firm. The software and its generated summaries do not constitute tax, financial, or legal advice. Users must verify all deductions and consult a licensed tax agent or accountant before lodging returns.\n\n'
              'KiloClaim is an independent software application and is NOT affiliated with, endorsed by, or connected to the Australian Taxation Office (ATO). Statutory mileage rates (e.g. 91c/km for 2026-27) are sourced from publicly available ATO published rates at ato.gov.au.',
        ),
        const _LegalSection(
          title: '2. User Responsibility for ATO Compliance',
          content:
              'The taxpayer is legally accountable to the ATO for the truthfulness, classification (Business vs Personal), and stated purpose of every logged trip. You agree to inspect and confirm the accuracy of your logbook entries and receipts before utilizing them for tax deduction claims.',
        ),
        const _LegalSection(
          title:
              '3. In-App Subscriptions & Billing (Apple App Store & Google Play Terms)',
          content:
              'Access to automated trip tracking, OCR receipt scanning, and ATO audit export reports requires an active subscription.\n\n'
              '• Payment: Payment is charged to your Apple ID or Google Play Account at confirmation of purchase.\n'
              '• Auto-Renewal: Subscriptions automatically renew unless auto-renew is cancelled at least 24 hours before the end of the current billing cycle.\n'
              '• Renewal Charges: Your account is charged for renewal within 24 hours prior to the end of the current period at the rate of the selected plan.\n'
              '• Subscription Management: You can manage or cancel your subscription at any time via your device Account Settings (App Store or Google Play Subscriptions). Any unused portion of a free trial period is forfeited when purchasing a subscription.',
        ),
        const _LegalSection(
          title: '4. Intellectual Property & License',
          content:
              'We grant you a revocable, non-exclusive, non-transferable license to download, install, and use KiloClaim for personal or sole trader record-keeping in accordance with these Terms.',
        ),
        const _LegalSection(
          title: '5. Limitation of Liability & Consumer Guarantees',
          content:
              'Our services come with non-excludable guarantees under Australian Consumer Law (Competition and Consumer Act 2010). Subject to those non-excludable rights, KiloClaim shall not be liable for any indirect, incidental, or tax-related penalties, fines, or loss of deductions arising from device inaccuracies, signal loss, user misclassification, or system interruption.',
        ),
        const _LegalSection(
          title: '6. Governing Law & Jurisdiction',
          content:
              'These Terms are governed by and construed in accordance with the laws of New South Wales and the Commonwealth of Australia. Any disputes arising hereunder shall be subject to the exclusive jurisdiction of the courts of New South Wales, Australia.',
        ),
        const _LegalSection(
          title: '7. Customer Support & Inquiries',
          content:
              'For any legal, technical, or customer support questions, contact us directly at methaspak@gmail.com.',
        ),
      ],
    );
  }
}

class _LegalSection extends StatelessWidget {
  final String title;
  final String content;

  const _LegalSection({
    required this.title,
    required this.content,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppType.bodyStrong.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            content,
            style: AppType.secondary.copyWith(
              color: AppColor.navyLine,
              height: 1.52,
            ),
          ),
        ],
      ),
    );
  }
}

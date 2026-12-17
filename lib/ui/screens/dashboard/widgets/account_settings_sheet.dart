import '../../../widgets/preferences_panel.dart';
import '../../../../services/tracking/location_permission_service.dart';
import '../../tracking/tracking_setup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../services/auth/supabase_auth_service.dart';
import '../../../../services/engine/tax_pack_share_helper.dart';
import '../../../../services/storage/local_backup_service.dart';
import '../../../../state/app_state.dart';
import '../../../widgets/account_avatar.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/legal_document_sheet.dart';
import '../../feedback/feedback_screen.dart';

class AccountSettingsSheet {
  static void show(BuildContext context, AppState appState) {
    HapticFeedback.mediumImpact();
    appState.prewarmAuthConnection();

    String section = 'Settings';
    bool isSyncing = false;
    bool isExporting = false;
    bool isSigningIn = false;

    AppBottomSheet.show(
      context,
      backgroundColor: AppColor.canvas,
      builder: (sCtx) {
        return ListenableBuilder(
          listenable: appState,
          builder: (_, __) => StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              final user = appState.currentUser;
              if (appState.isAuthenticated && section == 'Sign in') {
                section = 'Account & sync';
              }

              final schedule = appState.userProfile.workSchedule;
              final background = appState.locationPermissionStatus ==
                  AppLocationPermissionStatus.grantedBackground;
              return PreferencesPanel(
                  title: section,
                  closeLabel: 'Close settings',
                  onBack: section == 'Settings'
                      ? null
                      : () {
                          if (!isSigningIn && !isSyncing && !isExporting) {
                            setSheetState(() => section = 'Settings');
                          }
                        },
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (section == 'Settings') ...[
                          if (appState.isAuthenticated && user != null) ...[
                            _buildAccountProfileCard(
                              user: user,
                              syncSubtitle: _syncSubtitle(appState, isSyncing),
                              onTap: () => setSheetState(
                                  () => section = 'Account & sync'),
                            ),
                            const SizedBox(height: 20),
                          ] else if (!appState.isAuthenticated) ...[
                            Material(
                                color: AppColor.surfaceNavy,
                                borderRadius: BorderRadius.circular(22),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                    onTap: () => setSheetState(
                                        () => section = 'Sign in'),
                                    child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Row(children: [
                                          const CircleAvatar(
                                              backgroundColor:
                                                  AppColor.brandTint,
                                              child: Icon(LucideIcons.cloud,
                                                  color: AppColor.brand)),
                                          const SizedBox(width: 12),
                                          Expanded(
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                Text('Sign in',
                                                    style: AppType.section
                                                        .copyWith(
                                                            color:
                                                                Colors.white)),
                                                const SizedBox(height: 4),
                                                Text(
                                                    'Back up your records across devices.',
                                                    style: AppType.secondary
                                                        .copyWith(
                                                            color:
                                                                Colors.white)),
                                              ])),
                                          const Icon(LucideIcons.chevronRight,
                                              color: Colors.white, size: 18),
                                        ])))),
                            const SizedBox(height: 16),
                          ],
                          _sectionLabel('Recording'),
                          PreferenceGroup(children: [
                            _settingsRow(
                              icon: LucideIcons.navigation,
                              title: 'Automatic trip recording',
                              subtitle: background
                                  ? 'Background access enabled'
                                  : 'Set up background access',
                              onTap: () {
                                Navigator.of(sheetCtx).pop();
                                Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const TrackingSetupScreen()));
                              },
                            ),
                            const Divider(
                                height: 1, indent: 64, color: AppColor.line),
                            _settingsRow(
                              icon: LucideIcons.clock,
                              subtitle: schedule.enabled
                                  ? '${schedule.workDays.length} days · ${_time(schedule.startHour, schedule.startMinute)} – ${_time(schedule.endHour, schedule.endMinute)}'
                                  : 'Set your usual working days and times',
                              title: appState.userProfile.workSchedule.enabled
                                  ? 'Work hours · Active'
                                  : 'Work hours',
                              onTap: () =>
                                  setSheetState(() => section = 'Work hours'),
                            ),
                          ]),
                          const SizedBox(height: 20),
                          _sectionLabel('Data'),
                          PreferenceGroup(children: [
                            if (appState.isAuthenticated) ...[
                              _settingsRow(
                                icon: LucideIcons.cloud,
                                title: 'Account & sync',
                                subtitle: _syncSubtitle(appState, false),
                                onTap: () => setSheetState(
                                    () => section = 'Account & sync'),
                              ),
                              const Divider(
                                  height: 1, indent: 64, color: AppColor.line),
                            ],
                            _settingsRow(
                              icon: LucideIcons.database,
                              title: 'Manage data',
                              subtitle: 'Back up, restore or erase records',
                              onTap: () =>
                                  setSheetState(() => section = 'Manage data'),
                            ),
                          ]),
                          const SizedBox(height: 20),
                          _sectionLabel('Support'),
                          PreferenceGroup(children: [
                            _settingsRow(
                              icon: LucideIcons.messageSquare,
                              title: 'Send feedback',
                              onTap: () {
                                Navigator.of(sheetCtx).pop();
                                FeedbackScreen.show(context);
                              },
                            ),
                            const Divider(
                                height: 1, indent: 64, color: AppColor.line),
                            _settingsRow(
                              icon: LucideIcons.shield,
                              title: 'Privacy & terms',
                              onTap: () => LegalDocumentSheet.show(sheetCtx),
                            ),
                          ]),
                          if (appState.isAuthenticated) ...[
                            const SizedBox(height: 20),
                            _buildSignOutButton(
                              context: context,
                              sheetCtx: sCtx,
                              appState: appState,
                            ),
                          ],
                        ] else if (section == 'Work hours') ...[
                          Builder(
                            builder: (ctx) {
                              const dayLabels = [
                                (1, 'Mon'),
                                (2, 'Tue'),
                                (3, 'Wed'),
                                (4, 'Thu'),
                                (5, 'Fri'),
                                (6, 'Sat'),
                                (7, 'Sun'),
                              ];
                              Future<void> saveSchedule(
                                  WorkSchedule next) async {
                                await appState.updateUserProfile(
                                  appState.userProfile.copyWith(
                                    workSchedule: next,
                                  ),
                                );
                              }

                              return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const Text(
                                      'Quickly approve trips to saved work locations during these hours. Home commutes still need review.',
                                      style: AppType.secondary,
                                    ),
                                    const SizedBox(height: 16),
                                    PreferenceGroup(
                                      padding: const EdgeInsets.all(16),
                                      children: [
                                        SwitchListTile.adaptive(
                                          contentPadding: EdgeInsets.zero,
                                          title: const Text(
                                            'Enable work hours rules',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: AppColor.ink,
                                            ),
                                          ),
                                          subtitle: Text(
                                            '${_time(schedule.startHour, schedule.startMinute)} – ${_time(schedule.endHour, schedule.endMinute)}',
                                            style: const TextStyle(
                                              color: AppColor.inkMuted,
                                            ),
                                          ),
                                          value: schedule.enabled,
                                          onChanged: (val) => saveSchedule(
                                            schedule.copyWith(enabled: val),
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        _sectionLabel('Working days'),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          children: dayLabels.map((entry) {
                                            final isOn = schedule.workDays
                                                .contains(entry.$1);
                                            return FilterChip(
                                              label: Text(entry.$2),
                                              selected: isOn,
                                              onSelected: !schedule.enabled
                                                  ? null
                                                  : (selected) {
                                                      final nextDays =
                                                          Set<int>.from(schedule
                                                              .workDays);
                                                      if (selected) {
                                                        nextDays.add(entry.$1);
                                                      } else if (nextDays
                                                              .length >
                                                          1) {
                                                        nextDays
                                                            .remove(entry.$1);
                                                      }
                                                      saveSchedule(
                                                          schedule.copyWith(
                                                              workDays:
                                                                  nextDays));
                                                    },
                                            );
                                          }).toList(),
                                        ),
                                        const SizedBox(height: 16),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: OutlinedButton.icon(
                                                onPressed: !schedule.enabled
                                                    ? null
                                                    : () async {
                                                        final picked =
                                                            await showTimePicker(
                                                          context: ctx,
                                                          initialTime:
                                                              TimeOfDay(
                                                            hour: schedule
                                                                .startHour,
                                                            minute: schedule
                                                                .startMinute,
                                                          ),
                                                        );
                                                        if (picked != null) {
                                                          await saveSchedule(
                                                            schedule.copyWith(
                                                              startHour:
                                                                  picked.hour,
                                                              startMinute:
                                                                  picked.minute,
                                                            ),
                                                          );
                                                        }
                                                      },
                                                icon: const Icon(
                                                    LucideIcons.sunrise,
                                                    size: 16),
                                                label: Text(
                                                  'Start ${_time(schedule.startHour, schedule.startMinute)}',
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: OutlinedButton.icon(
                                                onPressed: !schedule.enabled
                                                    ? null
                                                    : () async {
                                                        final picked =
                                                            await showTimePicker(
                                                          context: ctx,
                                                          initialTime:
                                                              TimeOfDay(
                                                            hour: schedule
                                                                .endHour,
                                                            minute: schedule
                                                                .endMinute,
                                                          ),
                                                        );
                                                        if (picked != null) {
                                                          await saveSchedule(
                                                            schedule.copyWith(
                                                              endHour:
                                                                  picked.hour,
                                                              endMinute:
                                                                  picked.minute,
                                                            ),
                                                          );
                                                        }
                                                      },
                                                icon: const Icon(
                                                    LucideIcons.sunset,
                                                    size: 16),
                                                label: Text(
                                                  'End ${_time(schedule.endHour, schedule.endMinute)}',
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ]);
                            },
                          ),
                        ] else if (section == 'Sign in') ...[
                          _buildCloudSyncCard(
                              sheetCtx,
                              appState,
                              setSheetState,
                              isSyncing,
                              isSigningIn,
                              (val) => isSyncing = val,
                              (val) => isSigningIn = val),
                        ] else if (section == 'Account & sync') ...[
                          if (appState.isAuthenticated && user != null) ...[
                            _buildAccountProfileCard(
                              user: user,
                              syncSubtitle: null,
                              onTap: null,
                            ),
                            const SizedBox(height: 20),
                          ],
                          _buildCloudSyncCard(
                              sheetCtx,
                              appState,
                              setSheetState,
                              isSyncing,
                              isSigningIn,
                              (val) => isSyncing = val,
                              (val) => isSigningIn = val),
                          if (appState.isAuthenticated) ...[
                            const SizedBox(height: 20),
                            _buildSignOutButton(
                              context: context,
                              sheetCtx: sCtx,
                              appState: appState,
                            ),
                          ],
                        ] else ...[
                          Text('Manage the records stored on this device.',
                              style: AppType.body
                                  .copyWith(color: AppColor.inkMuted)),
                          const SizedBox(height: 20),
                          PreferenceGroup(children: [
                            _buildLocalBackupTile(
                                sheetCtx,
                                appState,
                                setSheetState,
                                isExporting,
                                (val) => isExporting = val),
                            _settingsRow(
                              icon: LucideIcons.upload,
                              title: 'Restore backup file',
                              subtitle:
                                  'Merge records, receipt images and pending drafts',
                              onTap: () => LocalBackupService.restoreFromFile(
                                  sheetCtx, appState),
                            ),
                          ]),
                          const SizedBox(height: 20),
                          PreferenceGroup(
                              color: AppColor.criticalTint,
                              children: [
                                ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14),
                                  minVerticalPadding: 16,
                                  leading: const Icon(LucideIcons.trash2,
                                      size: 22, color: AppColor.critical),
                                  title: Text(
                                      appState.isAuthenticated
                                          ? 'Delete Account & All Data'
                                          : 'Reset Local Data',
                                      style: AppType.cardTitle.copyWith(
                                          fontWeight: FontWeight.w500,
                                          color: AppColor.critical)),
                                  subtitle: Text(
                                      appState.isAuthenticated
                                          ? 'Permanently erase your account and records.'
                                          : 'Erase the records saved on this device.',
                                      style: AppType.body
                                          .copyWith(color: AppColor.inkMuted)),
                                  trailing: const Icon(LucideIcons.chevronRight,
                                      size: 18, color: AppColor.inkSubtle),
                                  onTap: () {
                                    Navigator.of(sCtx).pop();
                                    if (appState.isAuthenticated) {
                                      _showDeleteAccountConfirmation(
                                          context, appState);
                                    } else {
                                      _showResetLocalDataConfirmation(
                                          context, appState);
                                    }
                                  },
                                ),
                              ]),
                        ],
                      ]));
            },
          ),
        );
      },
    );
  }

  static Widget _buildAccountProfileCard({
    required AuthUser user,
    required String? syncSubtitle,
    required VoidCallback? onTap,
  }) {
    final trimmedName = (user.displayName ?? '').trim();
    final trimmedEmail = user.email.trim();
    final title = trimmedName.isNotEmpty
        ? trimmedName
        : (trimmedEmail.isNotEmpty ? trimmedEmail : 'Your account');
    final showEmailSubtitle = trimmedName.isNotEmpty && trimmedEmail.isNotEmpty;
    final providerText = AccountAvatar.signedInWithLabel(user.provider);
    final metaLine = syncSubtitle != null && syncSubtitle.isNotEmpty
        ? '$providerText · $syncSubtitle'
        : providerText;

    final content = Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          AccountAvatar(
            user: user,
            size: 46,
            showProviderBadge: true,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppType.cardTitle,
                ),
                if (showEmailSubtitle) ...[
                  const SizedBox(height: 2),
                  Text(
                    trimmedEmail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.secondary,
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  metaLine,
                  style: AppType.navLabel.copyWith(
                    fontWeight: FontWeight.w500,
                    color: AppColor.inkSubtle,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 8),
            const Icon(
              LucideIcons.chevronRight,
              size: 18,
              color: AppColor.inkSubtle,
            ),
          ],
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: AppColor.brandTint,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColor.hairline),
      ),
      child: onTap == null
          ? content
          : Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: onTap,
                child: content,
              ),
            ),
    );
  }

  static Widget _buildSignOutButton({
    required BuildContext context,
    required BuildContext sheetCtx,
    required AppState appState,
  }) {
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: AppColor.ink,
        backgroundColor: AppColor.surfaceMuted,
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      icon: const Icon(LucideIcons.logOut, size: 17, color: AppColor.ink),
      label: Text(
        'Sign out',
        style: AppType.bodyStrong.copyWith(
          letterSpacing: -0.1,
        ),
      ),
      onPressed: () => _showSignOutSheet(context, sheetCtx, appState),
    );
  }

  static void _showSignOutSheet(
    BuildContext context,
    BuildContext sheetCtx,
    AppState appState,
  ) {
    Navigator.of(sheetCtx).pop();
    final hasUnsynced = appState.hasUnsyncedChanges;

    AppBottomSheet.show(
      context,
      builder: (dCtx) => Container(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.paddingOf(dCtx).bottom + 16,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: AppColor.scrimMedium,
              blurRadius: 30,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColor.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColor.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    LucideIcons.logOut,
                    color: AppColor.ink,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sign Out',
                        style: AppType.metricSmall.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColor.ink,
                          letterSpacing: -0.45,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Choose what happens to data on this device',
                        style: AppType.secondary.copyWith(
                          height: 1.3,
                          letterSpacing: -0.15,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (hasUnsynced) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColor.attentionTint,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: AppColor.attention.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.cloudOff,
                        color: AppColor.attentionStrong, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Unsynced logs found. Keeping offline data ensures no tax evidence is lost.',
                        style: AppType.navLabel.copyWith(
                          fontWeight: FontWeight.w500,
                          color: AppColor.attentionStrong,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            Container(
              decoration: BoxDecoration(
                color: AppColor.surfaceSunken,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColor.line, width: 1),
              ),
              child: Column(
                children: [
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () async {
                        HapticFeedback.mediumImpact();
                        Navigator.of(dCtx).pop();
                        await appState.signOut(wipeLocalData: false);
                      },
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(18)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppColor.line.withValues(alpha: 0.8),
                                  width: 1,
                                ),
                              ),
                              child: const Icon(LucideIcons.smartphone,
                                  color: AppColor.surfaceNavy, size: 19),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Keep on this iPhone',
                                    style: AppType.cardTitle.copyWith(
                                      letterSpacing: -0.25,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Fast resume next time you sign in',
                                    style: AppType.secondary.copyWith(
                                      height: 1.25,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(LucideIcons.chevronRight,
                                size: 16, color: AppColor.line),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const Divider(
                      height: 1,
                      indent: 70,
                      endIndent: 16,
                      color: AppColor.line),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () async {
                        HapticFeedback.heavyImpact();
                        final confirmed = await _confirmWipeLocalData(context);
                        if (confirmed != true) {
                          return;
                        }
                        if (!context.mounted) {
                          return;
                        }
                        Navigator.of(dCtx).pop();
                        AppToast.show(context, 'Syncing & clearing device');
                        await appState.signOut(wipeLocalData: true);
                      },
                      borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(18)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: AppColor.surfaceMuted,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(LucideIcons.smartphoneNfc,
                                  color: AppColor.inkMuted, size: 19),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Remove from this iPhone',
                                    style: AppType.cardTitle.copyWith(
                                      letterSpacing: -0.25,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Safe for borrowed or shared devices',
                                    style: AppType.secondary.copyWith(
                                      height: 1.25,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(LucideIcons.chevronRight,
                                size: 16, color: AppColor.line),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 50,
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: AppColor.canvas,
                  foregroundColor: AppColor.ink,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.of(dCtx).pop(),
                child: Text(
                  'Cancel',
                  style: AppType.cardTitle.copyWith(
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _time(int h, int m) =>
      "${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}";

  static Widget _sectionLabel(String label) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 8),
        child: Text(label,
            style: AppType.secondary.copyWith(
                fontWeight: FontWeight.w600, color: AppColor.inkMuted)),
      );

  static Widget _settingsRow(
          {required IconData icon,
          required String title,
          String? subtitle,
          required VoidCallback? onTap}) =>
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        minLeadingWidth: 36,
        minVerticalPadding: 12,
        minTileHeight: 56,
        horizontalTitleGap: 12,
        leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
                color: AppColor.brandTint,
                borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 19, color: AppColor.brand)),
        title: Text(title,
            style: AppType.cardTitle
                .copyWith(fontWeight: FontWeight.w500, color: AppColor.ink)),
        subtitle:
            subtitle == null ? null : Text(subtitle, style: AppType.secondary),
        trailing: const Icon(LucideIcons.chevronRight,
            size: 18, color: AppColor.inkSubtle),
        onTap: onTap,
      );

  static String _syncSubtitle(AppState appState, bool isSyncing) {
    if (appState.syncStatus == SyncStatus.error) return 'Sync needs attention';
    if (appState.syncStatus == SyncStatus.syncing || isSyncing) {
      return 'Syncing…';
    }
    final lastSync = appState.lastSyncedAt;
    if (lastSync == null) return 'Not synced yet';
    final diff = DateTime.now().difference(lastSync);
    if (diff.inMinutes < 1) return 'Synced just now';
    if (diff.inMinutes < 60) return 'Synced ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Synced ${diff.inHours}h ago';
    return 'Synced ${diff.inDays}d ago';
  }

  static void _showDeleteAccountConfirmation(
      BuildContext context, AppState appState) {
    showAdaptiveDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog.adaptive(
        title: const Text(
          'Delete Account?',
          textAlign: TextAlign.center,
          style: AppType.section,
        ),
        content: Text(
          'All cloud backups, trips, and receipts will be permanently removed. This action cannot be undone.',
          textAlign: TextAlign.center,
          style: AppType.secondary.copyWith(color: AppColor.ink),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text(
              'Cancel',
              style:
                  TextStyle(fontWeight: FontWeight.w600, color: AppColor.brand),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColor.critical),
            onPressed: () async {
              Navigator.of(dialogCtx).pop();
              AppToast.show(context, 'Deleting account...', isError: true);
              final deleted = await appState.deleteAccount();
              if (!context.mounted) return;
              AppToast.show(
                context,
                deleted ? 'Account deleted' : 'Could not delete account',
                isError: !deleted,
              );
            },
            child: const Text(
              'Delete Account',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: AppColor.critical),
            ),
          ),
        ],
      ),
    );
  }

  static Future<bool?> _confirmWipeLocalData(BuildContext context) {
    return showAdaptiveDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog.adaptive(
        title: const Text(
          'Remove from this iPhone?',
          textAlign: TextAlign.center,
          style: AppType.section,
        ),
        content: Text(
          'Any trips not backed up to the cloud will be erased from this device.',
          textAlign: TextAlign.center,
          style: AppType.secondary.copyWith(color: AppColor.ink),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(
              'Cancel',
              style:
                  TextStyle(fontWeight: FontWeight.w600, color: AppColor.brand),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColor.critical),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(
              'Remove & Erase',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: AppColor.critical),
            ),
          ),
        ],
      ),
    );
  }

  static void _showResetLocalDataConfirmation(
      BuildContext context, AppState appState) {
    AppBottomSheet.show(
      context,
      builder: (dialogCtx) => Container(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.paddingOf(dialogCtx).bottom + 16,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: AppColor.scrimMedium,
              blurRadius: 30,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: _ResetLocalDataSheetContent(
          onExportTaxPack: () {
            Navigator.of(dialogCtx).pop();
            TaxPackShareHelper.shareTaxPack(context, appState);
          },
          onKeepData: () => Navigator.of(dialogCtx).pop(),
          onEraseAll: () async {
            Navigator.of(dialogCtx).pop();
            AppToast.show(context, 'Local data cleared', isError: true);
            await appState.resetLocalData();
          },
        ),
      ),
    );
  }

  static Widget _buildCloudSyncCard(
    BuildContext context,
    AppState appState,
    StateSetter setSheetState,
    bool isSyncing,
    bool isSigningIn,
    Function(bool) setSyncing,
    Function(bool) setSigningIn,
  ) {
    if (appState.isAuthenticated) {
      return PreferenceGroup(padding: const EdgeInsets.all(20), children: [
        const Text('Cloud sync', style: AppType.section),
        const SizedBox(height: 8),
        Text(_syncSubtitle(appState, isSyncing),
            style: AppType.body.copyWith(color: AppColor.inkMuted)),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          style:
              OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: const Icon(LucideIcons.refreshCw, size: 20),
          label: Text(isSyncing ? 'Syncing…' : 'Sync now'),
          onPressed: isSyncing
              ? null
              : () async {
                  setSheetState(() => setSyncing(true));
                  final result = await appState.triggerSyncToCloud();
                  if (!context.mounted) return;
                  setSheetState(() => setSyncing(false));
                  AppToast.show(
                    context,
                    result.success
                        ? 'Records synced'
                        : (result.errorMessage ?? 'Sync failed'),
                    isError: !result.success,
                  );
                },
        ),
      ]);
    }
    Future<void> signIn(bool apple) async {
      HapticFeedback.lightImpact();
      setSheetState(() => setSigningIn(true));
      final result = apple
          ? await appState.signInWithApple()
          : await appState.signInWithGoogle();
      if (!context.mounted) return;
      setSheetState(() => setSigningIn(false));
      final error = result.errorMessage;
      if (!result.success &&
          error != null &&
          !RegExp('cancel|dismiss|closed|1001', caseSensitive: false)
              .hasMatch(error)) {
        AppToast.show(context, error, isError: true);
      }
    }

    return PreferenceGroup(padding: const EdgeInsets.all(20), children: [
      const Align(
          alignment: Alignment.centerLeft,
          child: CircleAvatar(
              radius: 24,
              backgroundColor: AppColor.brandTint,
              child: Icon(LucideIcons.cloud, color: AppColor.brand))),
      const SizedBox(height: 16),
      const Text('Back up across devices', style: AppType.section),
      const SizedBox(height: 8),
      Text(
          'Your records are saved on this device. Sign in to connect cloud backup.',
          style: AppType.body.copyWith(color: AppColor.inkMuted)),
      const SizedBox(height: 20),
      FilledButton.icon(
        style: FilledButton.styleFrom(
            backgroundColor: AppColor.ink,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            padding: const EdgeInsets.all(16)),
        onPressed: isSigningIn ? null : () => signIn(true),
        icon: SvgPicture.asset('apple.svg',
            width: 18,
            height: 18,
            colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn)),
        label: const Text('Continue with Apple', textAlign: TextAlign.center),
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            foregroundColor: AppColor.ink,
            minimumSize: const Size.fromHeight(52),
            padding: const EdgeInsets.all(16)),
        onPressed: isSigningIn ? null : () => signIn(false),
        icon: SvgPicture.asset('google.svg', width: 18, height: 18),
        label: const Text('Continue with Google', textAlign: TextAlign.center),
      ),
      if (isSigningIn)
        const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Center(
                child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2)))),
    ]);
  }

  static Widget _buildLocalBackupTile(
      BuildContext context,
      AppState appState,
      StateSetter setSheetState,
      bool isExporting,
      Function(bool) setExporting) {
    return _settingsRow(
      icon: LucideIcons.download,
      title: isExporting ? 'Preparing backup…' : 'Export backup file',
      subtitle: 'Include receipt images and pending drafts',
      onTap: isExporting
          ? null
          : () async {
              HapticFeedback.lightImpact();
              setSheetState(() => setExporting(true));
              final success =
                  await LocalBackupService.exportBackupFile(context, appState);
              if (!context.mounted) return;
              setSheetState(() => setExporting(false));
              if (success) {
                AppToast.show(context, 'Backup file ready');
              }
            },
    );
  }
}

class _ResetLocalDataSheetContent extends StatefulWidget {
  const _ResetLocalDataSheetContent({
    required this.onExportTaxPack,
    required this.onKeepData,
    required this.onEraseAll,
  });

  final VoidCallback onExportTaxPack;
  final VoidCallback onKeepData;
  final Future<void> Function() onEraseAll;

  @override
  State<_ResetLocalDataSheetContent> createState() =>
      _ResetLocalDataSheetContentState();
}

class _ResetLocalDataSheetContentState
    extends State<_ResetLocalDataSheetContent> {
  bool _confirmEraseExpanded = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: AppColor.line,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(height: 18),

        // 1. Contextual Hierarchy: Icon badge + Title + 1-line subtitle
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColor.criticalTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                LucideIcons.trash2,
                color: AppColor.critical,
                size: 22,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reset local data?',
                    style: AppType.titleSmall.copyWith(letterSpacing: -0.4),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'This permanently removes data on this device.',
                    style:
                        AppType.secondary.copyWith(color: AppColor.inkSubtle),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 2. Grouping & Card Architecture: Scannable impact summary card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColor.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'WHAT WILL BE ERASED',
                style: AppType.navLabel.copyWith(
                  color: AppColor.inkSubtle,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 10),
              const _EraseImpactRow(
                icon: LucideIcons.car,
                label: 'Vehicle profiles & odometer baselines',
              ),
              const SizedBox(height: 8),
              const _EraseImpactRow(
                icon: LucideIcons.route,
                label: 'Recorded trip logs & GPS routes',
              ),
              const SizedBox(height: 8),
              const _EraseImpactRow(
                icon: LucideIcons.receipt,
                label: 'Saved receipt photos & attachments',
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // 3. Thumb-Friendly & Clear Action Hierarchy
        SizedBox(
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.brand,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: widget.onExportTaxPack,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(LucideIcons.fileSpreadsheet, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Export Tax Pack First',
                    style: AppType.cardTitle.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        SizedBox(
          height: 48,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppColor.ink,
              side: const BorderSide(color: AppColor.line, width: 1.1),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: widget.onKeepData,
            child: Text(
              'Keep My Data',
              style: AppType.bodyStrong.copyWith(letterSpacing: -0.2),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 4. Progressive Disclosure & De-cluttering: 2-step destructive confirm
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 200),
          crossFadeState: _confirmEraseExpanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          firstChild: Center(
            child: SizedBox(
              height: 44,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AppColor.critical,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: () => setState(() => _confirmEraseExpanded = true),
                child: Text(
                  'Erase All Data',
                  style: AppType.secondary.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColor.critical,
                  ),
                ),
              ),
            ),
          ),
          secondChild: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColor.criticalTint,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColor.critical.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'This action cannot be undone.',
                  textAlign: TextAlign.center,
                  style: AppType.secondary.copyWith(
                    color: AppColor.critical,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColor.critical,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: widget.onEraseAll,
                    child: Text(
                      'Confirm & Erase Everything',
                      style: AppType.bodyStrong.copyWith(
                        color: Colors.white,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EraseImpactRow extends StatelessWidget {
  const _EraseImpactRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColor.critical),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: AppType.secondary.copyWith(color: AppColor.ink),
          ),
        ),
      ],
    );
  }
}

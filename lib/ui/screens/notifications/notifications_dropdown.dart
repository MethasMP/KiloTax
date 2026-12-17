import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/preferences_panel.dart';
import 'package:provider/provider.dart';
import '../../../state/app_state.dart';
import '../evidence/evidence_review_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../services/notifications/notification_service.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';

class NotificationsDropdown extends StatefulWidget {
  final NotificationService notificationService;
  final VoidCallback? onNotificationAction;

  const NotificationsDropdown({
    super.key,
    required this.notificationService,
    this.onNotificationAction,
  });

  static Future<void> show(
    BuildContext context, {
    required NotificationService notificationService,
    VoidCallback? onNotificationAction,
  }) {
    return AppBottomSheet.show<void>(context,
        backgroundColor: AppColor.canvas,
        builder: (_) => NotificationsDropdown(
            notificationService: notificationService,
            onNotificationAction: onNotificationAction));
  }

  @override
  State<NotificationsDropdown> createState() => _NotificationsDropdownState();
}

class _NotificationsDropdownState extends State<NotificationsDropdown> {
  bool _unreadOnly = false;
  bool _opening = false;

  Future<void> _open(KiloClaimNotification item) async {
    if (_opening) return;
    _opening = true;
    HapticFeedback.lightImpact();
    try {
      await widget.notificationService.markAsRead(item.id);
      if (!mounted) return;
      final navigator = Navigator.of(context);
      final state = item.deepLinkRoute == '/evidence-review'
          ? context.read<AppState?>()
          : null;
      navigator.pop();
      final vehicleId = item.data?['vehicleId'];
      final financialYear = item.data?['financialYear'];
      if (state != null &&
          vehicleId is String &&
          financialYear is String &&
          state.vehicles.any((vehicle) => vehicle.id == vehicleId)) {
        navigator.push(MaterialPageRoute<void>(
            builder: (_) => EvidenceReviewScreen(
                appState: state,
                vehicleId: vehicleId,
                financialYear: financialYear)));
      }
      widget.onNotificationAction?.call();
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.notificationService;
    final all = service.notifications;
    final unread = service.unreadCount;
    final items = all.where((item) => !_unreadOnly || !item.isRead).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final today = DateUtils.dateOnly(DateTime.now());
    String group(DateTime stamp) {
      final local = stamp.toLocal();
      if (DateUtils.isSameDay(today, local)) return 'Today';
      if (DateUtils.isSameDay(
          DateTime(today.year, today.month, today.day - 1), local)) {
        return 'Yesterday';
      }
      return MaterialLocalizations.of(context).formatMediumDate(local) +
          (local.year == today.year ? '' : ', ${local.year}');
    }

    final sections = <String, List<KiloClaimNotification>>{};
    for (final item in items) {
      (sections[group(item.timestamp)] ??= []).add(item);
    }
    return PreferencesPanel(
        title: 'Notifications',
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (all.isNotEmpty) ...[
            Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final filter in [false, true])
                    ChoiceChip(
                        showCheckmark: false,
                        selectedColor: AppColor.surfaceNavy,
                        backgroundColor: AppColor.surface,
                        side: BorderSide.none,
                        labelStyle: AppType.cardTitle.copyWith(
                            color: _unreadOnly == filter
                                ? Colors.white
                                : AppColor.ink),
                        label: Text(filter ? 'Unread ($unread)' : 'All'),
                        selected: _unreadOnly == filter,
                        onSelected: (_) =>
                            setState(() => _unreadOnly = filter)),
                  if (unread > 0)
                    TextButton(
                        onPressed: () async {
                          HapticFeedback.lightImpact();
                          await service.markAllAsRead();
                          if (mounted) setState(() {});
                        },
                        child: const Text('Mark all as read')),
                ]),
            const SizedBox(height: 12),
          ],
          if (items.isEmpty)
            PreferenceGroup(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
                children: [
                  Center(
                      child: CircleAvatar(
                          radius: 30,
                          backgroundColor: AppColor.brandTint,
                          child: Icon(
                              all.isEmpty
                                  ? LucideIcons.bell
                                  : LucideIcons.check,
                              color: AppColor.brand,
                              size: 26))),
                  const SizedBox(height: 16),
                  Text(all.isEmpty ? 'No notifications yet' : 'All caught up',
                      textAlign: TextAlign.center, style: AppType.section),
                  const SizedBox(height: 6),
                  Text(
                      all.isEmpty
                          ? 'Newly detected trips and tax reminders appear here.'
                          : 'Select All to see notifications you’ve read.',
                      textAlign: TextAlign.center,
                      style: AppType.secondary),
                ]),
          for (final section in sections.entries) ...[
            Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 8),
                child: Semantics(
                    header: true,
                    child: Text(section.key, style: AppType.bodyStrong))),
            PreferenceGroup(children: [
              for (final item in section.value) ...[
                if (item != section.value.first)
                  const Divider(height: 1, indent: 66, color: AppColor.line),
                _NotificationTile(notification: item, onTap: () => _open(item)),
              ]
            ]),
            const SizedBox(height: 18),
          ],
        ]));
  }
}

class _NotificationTile extends StatelessWidget {
  final KiloClaimNotification notification;
  final VoidCallback onTap;

  const _NotificationTile({
    required this.notification,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final IconData icon;
    final Color iconBg;
    final Color iconColor;

    switch (notification.type) {
      case KiloClaimNotificationType.tripDetected:
        icon = LucideIcons.car;
        iconBg = AppColor.brandTint;
        iconColor = AppColor.brandBright;
        break;
      case KiloClaimNotificationType.dailySummary:
        icon = LucideIcons.clipboardCheck;
        iconBg = AppColor.positiveTint;
        iconColor = AppColor.positiveStrong;
        break;
      case KiloClaimNotificationType.logbookReminder:
        icon = LucideIcons.calendarDays;
        iconBg = AppColor.brandTint;
        iconColor = AppColor.brand;
        break;
      case KiloClaimNotificationType.complianceAlert:
        icon = LucideIcons.triangleAlert;
        iconBg = AppColor.attentionTintSoft;
        iconColor = AppColor.attention;
        break;
      case KiloClaimNotificationType.eofyAlert:
        icon = LucideIcons.calendarClock;
        iconBg = AppColor.attentionTintSoft;
        iconColor = AppColor.attention;
        break;
    }

    final time = TimeOfDay.fromDateTime(notification.timestamp.toLocal())
        .format(context);
    return Semantics(
        button: true,
        label: notification.isRead ? 'Read' : 'Unread',
        child: InkWell(
            onTap: onTap,
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                              color: iconBg,
                              borderRadius: BorderRadius.circular(14)),
                          child: Icon(icon, size: 20, color: iconColor)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Row(children: [
                              Expanded(
                                  child: Text(notification.title,
                                      style: AppType.cardTitle.copyWith(
                                          fontWeight: notification.isRead
                                              ? FontWeight.w500
                                              : FontWeight.w700))),
                              if (!notification.isRead)
                                const Padding(
                                    padding: EdgeInsets.only(left: 8),
                                    child: CircleAvatar(
                                        radius: 4,
                                        backgroundColor: AppColor.brand)),
                            ]),
                            const SizedBox(height: 4),
                            Text(notification.body, style: AppType.secondary),
                            const SizedBox(height: 8),
                            Text(time,
                                style: AppType.navLabel
                                    .copyWith(color: AppColor.inkMuted)),
                          ])),
                    ]))));
  }
}

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/layout/viewport_budget.dart';
import '../../core/theme/app_color.dart';
import '../../core/theme/app_typography.dart';

class PreferencesPanel extends StatelessWidget {
  const PreferencesPanel(
      {super.key,
      required this.title,
      required this.child,
      this.onBack,
      this.closeLabel = 'Close'});
  final String title;
  final Widget child;
  final VoidCallback? onBack;
  final String closeLabel;

  @override
  Widget build(BuildContext context) => SafeArea(
      top: false,
      child: LayoutBuilder(builder: (context, constraints) {
        final budget = ViewportBudget.fromConstraints(context, constraints);
        final inset = budget.isNarrow ? 16.0 : 20.0;
        final scrollHeader =
            budget.isAccessibilityText || budget.effectiveHeight < 360;
        final header = Padding(
            padding: EdgeInsets.fromLTRB(inset, 10, inset, 10),
            child: Column(children: [
              Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                      color: AppColor.line,
                      borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 10),
              Row(children: [
                if (onBack != null)
                  IconButton(
                      tooltip: 'Back to Settings',
                      onPressed: onBack,
                      icon: const Icon(LucideIcons.chevronLeft)),
                Expanded(
                    child: Semantics(
                        header: true,
                        child: Text(title, style: AppType.title))),
                IconButton(
                    tooltip: closeLabel,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const CircleAvatar(
                        radius: 17,
                        backgroundColor: AppColor.surface,
                        child: Icon(LucideIcons.x,
                            size: 18, color: AppColor.ink))),
              ]),
            ]));
        return ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: 620, maxHeight: constraints.maxHeight * .94),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!scrollHeader) header,
                  Flexible(
                      child: SingleChildScrollView(
                          key: ValueKey(title),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (scrollHeader) header,
                                Padding(
                                    padding: EdgeInsets.fromLTRB(
                                        inset, 0, inset, 24),
                                    child: child),
                              ]))),
                ]));
      }));
}

class PreferenceGroup extends StatelessWidget {
  const PreferenceGroup(
      {super.key,
      required this.children,
      this.padding = EdgeInsets.zero,
      this.color = AppColor.surface});
  final List<Widget> children;
  final EdgeInsets padding;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
      color: color,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: AppColor.hairline)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
          padding: padding,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children)));
}

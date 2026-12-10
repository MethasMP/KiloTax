import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/theme/app_color.dart';
import '../../core/theme/app_space.dart';

/// Shared modal bottom sheet container and launcher for consistent
/// top radius, drag handle, surface color, and keyboard inset handling.
class AppBottomSheet extends StatelessWidget {
  final Widget child;
  final Color? backgroundColor;
  final EdgeInsetsGeometry? padding;
  final bool showDragHandle;

  const AppBottomSheet({
    super.key,
    required this.child,
    this.backgroundColor,
    this.padding,
    this.showDragHandle = true,
  });

  static Future<T?> show<T>(
    BuildContext context, {
    required WidgetBuilder builder,
    bool isScrollControlled = true,
    bool useSafeArea = true,
    bool isDismissible = true,
    bool enableDrag = true,
    Color backgroundColor = Colors.transparent,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      backgroundColor: backgroundColor,
      shape: RoundedRectangleBorder(borderRadius: R.sheetTopR),
      builder: builder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = math.max(
      MediaQuery.viewInsetsOf(context).bottom,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    return Material(
      color: backgroundColor ?? AppColor.surface,
      borderRadius: R.sheetTopR,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding ??
            EdgeInsets.fromLTRB(
              S.xl,
              showDragHandle ? S.md : S.xl,
              S.xl,
              bottomInset + S.lg,
            ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showDragHandle) ...[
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
              const SizedBox(height: S.lg),
            ],
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

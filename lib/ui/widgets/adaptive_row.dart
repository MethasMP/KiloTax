import 'package:flutter/material.dart';

import '../../core/layout/app_text_scale.dart';

/// Keeps compact rows at ordinary text sizes and lets their contents reflow
/// at accessibility sizes. Flexible cells become full-width when reflowing.
class AdaptiveRow extends StatelessWidget {
  final List<Widget> children;
  final MainAxisAlignment mainAxisAlignment;
  final MainAxisSize mainAxisSize;
  final CrossAxisAlignment crossAxisAlignment;
  final TextBaseline? textBaseline;

  const AdaptiveRow({
    super.key,
    required this.children,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.mainAxisSize = MainAxisSize.max,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.textBaseline,
  });

  Widget _buildRow() {
    return Row(
      mainAxisAlignment: mainAxisAlignment,
      mainAxisSize: mainAxisSize,
      crossAxisAlignment: crossAxisAlignment,
      textBaseline: textBaseline,
      children: children,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!AppTextScale.isAccessibility(context)) {
      return _buildRow();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return _buildRow();
        }
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final child in children)
              if (child is! Spacer)
                if (child is Flexible)
                  SizedBox(width: double.infinity, child: child.child)
                else
                  child,
          ],
        );
      },
    );
  }
}

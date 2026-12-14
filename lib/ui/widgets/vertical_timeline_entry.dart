import 'package:flutter/material.dart';

import '../../core/theme/app_color.dart';

/// Places an entry on a vertical rail that grows with its content.
class VerticalTimelineEntry extends StatelessWidget {
  const VerticalTimelineEntry({
    super.key,
    required this.child,
    required this.connectAbove,
    required this.connectBelow,
    required this.markerColor,
    this.markerOffset = 18,
  });

  final Widget child;
  final bool connectAbove;
  final bool connectBelow;
  final Color markerColor;
  final double markerOffset;

  @override
  Widget build(BuildContext context) {
    const markerSize = 10.0;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 24),
          child: child,
        ),
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: markerSize,
          child: ExcludeSemantics(
            child: Stack(
              children: [
                if (connectAbove)
                  Positioned(
                    left: 4,
                    top: 0,
                    height: markerOffset,
                    width: 2,
                    child: const ColoredBox(color: AppColor.line),
                  ),
                if (connectBelow)
                  Positioned(
                    left: 4,
                    top: markerOffset,
                    bottom: 0,
                    width: 2,
                    child: const ColoredBox(color: AppColor.line),
                  ),
                Positioned(
                  top: markerOffset - markerSize / 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: markerColor,
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: markerSize),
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

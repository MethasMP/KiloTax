import 'package:flutter/widgets.dart';

import '../theme/app_space.dart';
import 'app_text_scale.dart';

enum WidthClass { compactNarrow, regular, expanded }

enum DensityTier { micro, compact, regular, spacious }

/// Viewport-budgeted layout snapshot derived from local [BoxConstraints] and
/// the active [TextScaler].
///
/// Screens should branch density and spacing from [ViewportBudget] rather than
/// raw full-window `MediaQuery.sizeOf(context)` checks so system nav bars,
/// punch-hole status bars, sticky footers, and OEM font scaling are accounted
/// for automatically.
@immutable
class ViewportBudget {
  final double maxWidth;
  final double maxHeight;
  final TextScaler textScaler;

  const ViewportBudget({
    required this.maxWidth,
    required this.maxHeight,
    required this.textScaler,
  });

  factory ViewportBudget.fromConstraints(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    return ViewportBudget(
      maxWidth: constraints.maxWidth,
      maxHeight: constraints.maxHeight,
      textScaler: MediaQuery.textScalerOf(context),
    );
  }

  double get bodyScale => textScaler.scale(14.0) / 14.0;

  double get effectiveHeight => maxHeight / bodyScale.clamp(1.0, 2.0);

  bool get isAccessibilityText =>
      bodyScale > AppTextScale.accessibilityThreshold;

  WidthClass get widthClass {
    if (maxWidth < 372) return WidthClass.compactNarrow;
    if (maxWidth < 600) return WidthClass.regular;
    return WidthClass.expanded;
  }

  DensityTier get density {
    if (effectiveHeight < 520 || maxHeight < 460) {
      return DensityTier.micro;
    }
    if (effectiveHeight < 650) {
      return DensityTier.compact;
    }
    if (effectiveHeight < 760) {
      return DensityTier.regular;
    }
    return DensityTier.spacious;
  }

  double get heroCanvasHeight => switch (density) {
        DensityTier.micro => 0.0,
        DensityTier.compact => 72.0,
        DensityTier.regular => 92.0,
        DensityTier.spacious => 108.0,
      };

  double get sectionGap => switch (density) {
        DensityTier.micro => S.md,
        DensityTier.compact => S.md,
        DensityTier.regular => S.xl,
        DensityTier.spacious => S.xxl,
      };

  bool get isCompact =>
      density == DensityTier.micro || density == DensityTier.compact;

  bool get isNarrow => widthClass == WidthClass.compactNarrow;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ViewportBudget &&
        other.maxWidth == maxWidth &&
        other.maxHeight == maxHeight &&
        other.textScaler == textScaler;
  }

  @override
  int get hashCode => Object.hash(maxWidth, maxHeight, textScaler);

  @override
  String toString() =>
      'ViewportBudget(maxWidth: $maxWidth, maxHeight: $maxHeight, '
      'bodyScale: ${bodyScale.toStringAsFixed(2)}, '
      'widthClass: $widthClass, density: $density)';
}

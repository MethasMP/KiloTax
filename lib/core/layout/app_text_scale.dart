import 'package:flutter/widgets.dart';

/// Unified text-scaling policy for KiloClaim.
///
/// Supports WCAG 1.4.4 accessibility scaling up to 2.0x globally while giving
/// layout code one canonical threshold ([accessibilityThreshold]) instead of
/// ad-hoc `MediaQuery.textScalerOf` comparisons.
class AppTextScale {
  AppTextScale._();

  static const double minScale = 0.85;
  static const double maxScale = 2.0;
  static const double accessibilityThreshold = 1.35;

  /// Effective scale factor evaluated at the canonical 14sp body size so
  /// Android 14+ non-linear font curves are measured accurately.
  static double bodyScale(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(14.0) / 14.0;

  /// True when the user's system text scaling exceeds standard compact/large
  /// OEM presets (such as ColorOS 1.15x) and layouts should reflow into
  /// accessibility-first vertical stacks.
  static bool isAccessibility(BuildContext context) =>
      bodyScale(context) > accessibilityThreshold;

  /// Clamps a [TextScaler] to KiloClaim's supported [minScale]..[maxScale]
  /// range without disabling user accessibility scaling.
  static TextScaler clamp(TextScaler scaler) =>
      scaler.clamp(minScaleFactor: minScale, maxScaleFactor: maxScale);
}

/// Bounds large display headlines (`>= 24sp`) so hero copy stays scannable on
/// compact viewports while body copy continues to scale up to [AppTextScale.maxScale].
class DisplayTextClamp extends StatelessWidget {
  final Widget child;
  final double maxScaleFactor;

  const DisplayTextClamp({
    super.key,
    required this.child,
    this.maxScaleFactor = 1.25,
  });

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    return MediaQuery(
      data: mediaQuery.copyWith(
        textScaler: mediaQuery.textScaler.clamp(
          minScaleFactor: AppTextScale.minScale,
          maxScaleFactor: maxScaleFactor,
        ),
      ),
      child: child,
    );
  }
}

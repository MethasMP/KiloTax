import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../../../core/layout/app_text_scale.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_typography.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/kiloclaim_brand_lockup.dart';
import '../../widgets/layout/adaptive_action_page.dart';
import '../../widgets/legal_document_sheet.dart';
import '../home/main_scaffold_screen.dart';
import '../onboarding/onboarding_flow_screen.dart';

/// Authentication Screen aligned with KiloClaim standard design system
class SignInScreen extends StatefulWidget {
  final VoidCallback? onAuthSuccess;
  final VoidCallback? onContinueAsGuest;

  const SignInScreen({
    super.key,
    this.onAuthSuccess,
    this.onContinueAsGuest,
  });

  /// Pre-warms SVG assets used on the sign-in screen so the first frame
  /// renders without waiting on asset loading and SVG parsing.
  static Future<void> precacheAssets() async {
    for (final asset in const ['apple.svg', 'google.svg']) {
      final loader = SvgAssetLoader(asset);
      await svg.cache.putIfAbsent(
        loader.cacheKey(null),
        () => loader.loadBytes(null),
      );
    }
  }

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _isSigningInApple = false;
  bool _isSigningInGoogle = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<AppState>().prewarmAuthConnection();
      }
    });
  }

  void _handleContinueAsGuest(BuildContext context) {
    if (_isBusy) return;
    HapticFeedback.mediumImpact();
    final appState = context.read<AppState>();
    appState.setGuestMode(true);

    if (widget.onContinueAsGuest != null) {
      widget.onContinueAsGuest!();
      return;
    }
    if (appState.hasVehicle) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const MainScaffoldScreen()),
      );
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
            builder: (_) => const OnboardingFlowScreen(initialStep: 1)),
      );
    }
  }

  bool get _isBusy => _isSigningInApple || _isSigningInGoogle;

  @override
  Widget build(BuildContext context) {
    final isAppleFirst = defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    return PopScope(
      canPop: !_isBusy,
      child: AdaptiveActionPage(
        backgroundColor: AppColor.canvas,
        centerWhenFits: false,
        systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: AppColor.canvas,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        bodyBuilder: (context, budget) {
          final isCompact = budget.isCompact || budget.isAccessibilityText;
          final authButtons = isAppleFirst
              ? <Widget>[
                  _buildAppleButton(context),
                  const SizedBox(height: 10),
                  _buildGoogleButton(context),
                ]
              : <Widget>[
                  _buildGoogleButton(context),
                  const SizedBox(height: 10),
                  _buildAppleButton(context),
                ];
          return ConstrainedBox(
            constraints: BoxConstraints(minHeight: budget.maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(context),
                      SizedBox(height: isCompact ? 14 : 22),
                      Semantics(
                        header: true,
                        child: DisplayTextClamp(
                          child: Text(
                            'Log your work trips',
                            style: AppType.title.copyWith(
                              color: AppColor.ink,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: isCompact ? 14 : 20),
                      _TripPreview(compact: isCompact),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Sign in to back up your logbook.',
                          textAlign: TextAlign.center,
                          style: AppType.secondary.copyWith(
                            color: AppColor.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ...authButtons,
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _isBusy ? null : _showGuestOptions,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColor.ink,
                            minimumSize: const Size(48, 48),
                          ),
                          child: const Text(
                            'Continue without an account',
                            textAlign: TextAlign.center,
                            style: AppType.bodyStrong,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'By continuing, you agree to our',
                          textAlign: TextAlign.center,
                          style: AppType.secondary.copyWith(
                            color: AppColor.inkSubtle,
                          ),
                        ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          children: [
                            _legalLink('Terms of Service', LegalTab.terms),
                            _legalLink('Privacy Policy', LegalTab.privacy),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAppleButton(BuildContext context) => ConstrainedBox(
        key: const ValueKey('sign-in-apple'),
        constraints: const BoxConstraints(minHeight: 52),
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColor.surfaceNavy,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            disabledBackgroundColor:
                AppColor.surfaceNavy.withValues(alpha: 0.6),
            disabledForegroundColor: Colors.white.withValues(alpha: 0.6),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 0,
          ),
          onPressed: _isBusy
              ? null
              : () async {
                  HapticFeedback.mediumImpact();
                  setState(() => _isSigningInApple = true);
                  final appState = context.read<AppState>();
                  bool navigatedOptimistically = false;

                  final authRes = await appState.signInWithApple(
                    onLocalSuccess: (optimisticUser) {
                      navigatedOptimistically = true;
                      if (mounted) {
                        setState(() => _isSigningInApple = false);
                        _onAuthSuccess(context, appState);
                      }
                    },
                  );
                  if (!mounted || navigatedOptimistically) {
                    return;
                  }
                  setState(() => _isSigningInApple = false);

                  if (authRes.success) {
                    if (!navigatedOptimistically &&
                        authRes.user != null &&
                        context.mounted) {
                      _onAuthSuccess(context, appState);
                    }
                  } else if (context.mounted &&
                      !_isIgnorable(authRes.errorMessage)) {
                    _showErrorDialog(context, authRes.errorMessage ?? '');
                  }
                },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isSigningInApple)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              else
                SvgPicture.asset(
                  'apple.svg',
                  width: 18,
                  height: 18,
                  colorFilter:
                      const ColorFilter.mode(Colors.white, BlendMode.srcIn),
                ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  _isSigningInApple
                      ? 'Connecting Apple...'
                      : 'Continue with Apple',
                  style: AppType.cardTitle.copyWith(
                    color: Colors.white,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _buildGoogleButton(BuildContext context) => ConstrainedBox(
        key: const ValueKey('sign-in-google'),
        constraints: const BoxConstraints(minHeight: 52),
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            backgroundColor: AppColor.surface,
            foregroundColor: AppColor.ink,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            side: const BorderSide(color: AppColor.line, width: 1),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 0,
          ),
          onPressed: _isBusy
              ? null
              : () async {
                  HapticFeedback.mediumImpact();
                  setState(() => _isSigningInGoogle = true);
                  final appState = context.read<AppState>();
                  bool navigatedOptimistically = false;

                  final authRes = await appState.signInWithGoogle(
                    onLocalSuccess: (optimisticUser) {
                      navigatedOptimistically = true;
                      if (mounted) {
                        setState(() => _isSigningInGoogle = false);
                        _onAuthSuccess(context, appState);
                      }
                    },
                  );
                  if (!mounted || navigatedOptimistically) {
                    return;
                  }
                  setState(() => _isSigningInGoogle = false);

                  if (authRes.success) {
                    if (!navigatedOptimistically &&
                        authRes.user != null &&
                        context.mounted) {
                      _onAuthSuccess(context, appState);
                    }
                  } else if (context.mounted &&
                      !_isIgnorable(authRes.errorMessage)) {
                    _showErrorDialog(context, authRes.errorMessage ?? '');
                  }
                },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isSigningInGoogle)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(AppColor.ink),
                  ),
                )
              else
                SvgPicture.asset(
                  'google.svg',
                  width: 18,
                  height: 18,
                ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  _isSigningInGoogle
                      ? 'Connecting Google...'
                      : 'Continue with Google',
                  style: AppType.cardTitle.copyWith(
                    letterSpacing: -0.2,
                    color: AppColor.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _buildHeader(BuildContext context) {
    final canGoBack = Navigator.of(context).canPop();
    return Row(
      children: [
        if (canGoBack)
          IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            color: AppColor.ink,
            onPressed: _isBusy ? null : () => Navigator.of(context).maybePop(),
            icon: const BackButtonIcon(),
          ),
        const Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              KiloClaimBrandMark(size: 28),
              SizedBox(width: 8),
              Flexible(
                child: Text('KiloClaim',
                    style: AppType.section, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
        if (canGoBack) const SizedBox(width: kMinInteractiveDimension),
      ],
    );
  }

  void _showGuestOptions() {
    if (_isBusy) return;
    _showEntrySheet(
      title: 'Start on this device',
      description:
          'Your trips and receipts are saved on this device only. They cannot be recovered if it is lost or the app is deleted. You can sign in later to add backup.',
      action: 'Continue on this device',
      onContinue: () => _handleContinueAsGuest(context),
    );
  }

  void _showEntrySheet(
      {required String title,
      required String description,
      required String action,
      VoidCallback? onContinue}) {
    AppBottomSheet.show<void>(
      context,
      builder: (sheetContext) => AppBottomSheet(
        backgroundColor: AppColor.canvas,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: AppType.titleSmall),
              const SizedBox(height: 16),
              Text(description, style: AppType.body),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: AppColor.ink,
                    foregroundColor: AppColor.surface,
                    minimumSize: const Size(48, 52),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 16)),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  onContinue?.call();
                },
                child: Text(action, textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _legalLink(String label, LegalTab tab) => TextButton(
        onPressed: () => LegalDocumentSheet.show(context, initialTab: tab),
        style: TextButton.styleFrom(
          foregroundColor: AppColor.inkMuted,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          textStyle: AppType.secondary.copyWith(
            fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            decoration: TextDecoration.underline,
          ),
        ),
        child: Text(label),
      );

  bool _isIgnorable(String? error) {
    if (error == null) return true;
    final lower = error.toLowerCase();
    return lower.contains('cancel') ||
        lower.contains('1001') || // Apple user cancelled
        lower.contains('canceled');
  }

  String _cleanErrorMessage(String? raw) {
    if (raw == null) return 'Couldn’t sign in. Try again.';
    final lower = raw.toLowerCase();
    if (lower.contains('1000') || lower.contains('unknown')) {
      return 'Apple Sign In is unavailable on this device. Please ensure you are signed into an Apple ID in device Settings.';
    }
    if (lower.contains('network') ||
        lower.contains('socket') ||
        lower.contains('timeout')) {
      return 'Unable to connect to server. Please check your internet connection.';
    }
    return 'Try signing in again or choose another sign-in option.';
  }

  void _showErrorDialog(BuildContext context, String message) {
    showAdaptiveDialog(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: const Text('Couldn’t sign in'),
        content: Text(_cleanErrorMessage(message)),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _showGuestOptions();
            },
            child: const Text(
              'Continue without an account',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColor.brand,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Try again',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  void _onAuthSuccess(BuildContext context, AppState appState) {
    if (widget.onAuthSuccess != null) {
      widget.onAuthSuccess!();
      return;
    }
    if (appState.hasVehicle) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const MainScaffoldScreen()),
      );
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
            builder: (_) => const OnboardingFlowScreen(initialStep: 1)),
      );
    }
  }
}

/// A sample record illustrating the contents of a work trip.
class _TripPreview extends StatelessWidget {
  final bool compact;
  const _TripPreview({required this.compact});

  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
          color: AppColor.surfaceNavy, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Example trip',
            style: AppType.secondary.copyWith(color: AppColor.onNavyMuted)),
        const SizedBox(height: 10),
        Text('24.6', style: AppType.metric.copyWith(color: AppColor.onNavy)),
        const SizedBox(height: 2),
        Text('km',
            style: AppType.secondary.copyWith(color: AppColor.onNavyMuted)),
        if (!compact) ...[
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: const SizedBox(
              height: 144,
              width: double.infinity,
              child: CustomPaint(painter: _SampleRoutePainter()),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text('Workshop → Richmond',
            style: AppType.bodyStrong.copyWith(
              color: AppColor.onNavy,
              fontWeight: FontWeight.w500,
            )),
        const Divider(height: 22, color: AppColor.navyLine),
        Row(children: [
          const Icon(Icons.receipt_outlined,
              size: 16, color: AppColor.onNavyMuted),
          const SizedBox(width: 8),
          Expanded(
              child: Text('1 fuel receipt attached',
                  style:
                      AppType.secondary.copyWith(color: AppColor.onNavyMuted))),
        ])
      ]));
}

class _SampleRoutePainter extends CustomPainter {
  const _SampleRoutePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const mapBg = Color(0xFF252A26);
    const gridColor = Color(0xFF343A35);
    const roadBandColor = Color(0xFF31403D);
    const routeColor = Color(0xFFEB8B60);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = mapBg);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (int i = 1; i <= 7; i++) {
      final x = w * (i / 8);
      canvas.drawLine(Offset(x + 6, 0), Offset(x - 10, h), gridPaint);
    }
    for (int i = 1; i <= 4; i++) {
      final y = h * (i / 5);
      canvas.drawLine(Offset(0, y - 4), Offset(w, y + 6), gridPaint);
    }

    final river = Path()
      ..moveTo(w * 0.66, 0)
      ..quadraticBezierTo(w * 0.62, h * 0.45, w * 0.78, h);
    canvas.drawPath(
      river,
      Paint()
        ..color = roadBandColor
        ..strokeWidth = 16
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    final start = Offset(w * 0.12, h * 0.80);
    final end = Offset(w * 0.85, h * 0.20);
    final route = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(w * 0.31, h * 0.80)
      ..lineTo(w * 0.36, h * 0.50)
      ..lineTo(w * 0.57, h * 0.52)
      ..lineTo(w * 0.64, h * 0.30)
      ..lineTo(end.dx, end.dy);
    canvas.drawPath(
      route,
      Paint()
        ..color = routeColor
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    canvas.drawCircle(start, 6.5, Paint()..color = AppColor.canvas);
    canvas.drawCircle(start, 3.5, Paint()..color = mapBg);

    canvas.drawCircle(end, 9.5, Paint()..color = AppColor.canvas);
    canvas.drawCircle(end, 6.5, Paint()..color = routeColor);

    canvas.restore();
  }

  @override
  bool shouldRepaint(_SampleRoutePainter oldDelegate) => false;
}

import '../../widgets/kiloclaim_brand_lockup.dart';
import '../../widgets/adaptive_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_constants.dart';
import '../../../state/app_state.dart';
import '../../../core/theme/app_typography.dart';
import '../../widgets/legal_document_sheet.dart';
import '../home/main_scaffold_screen.dart';
import '../onboarding/onboarding_flow_screen.dart';
import '../../../core/theme/app_color.dart';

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
    // Warm DNS & TLS socket in background immediately on screen entrance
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
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: AppColor.canvas,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: PopScope(
          canPop: !_isBusy,
          child: Scaffold(
            backgroundColor: AppColor.canvas,
            body: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                        sliver:
                            SliverToBoxAdapter(child: _buildHeader(context)),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                        sliver: SliverFillRemaining(
                          hasScrollBody: false,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (MediaQuery.sizeOf(context).height >= 680 &&
                                  MediaQuery.textScalerOf(context).scale(1) <=
                                      1.3)
                                const Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(bottom: 24),
                                    child: _BackupIllustration(),
                                  ),
                                )
                              else
                                const Spacer(),
                              Text('Back up your tax records',
                                  style: MediaQuery.textScalerOf(context)
                                              .scale(1) >
                                          1.3
                                      ? AppType.titleSmall
                                      : AppType.title),
                              const SizedBox(height: 8),
                              Text(
                                'Sign in to back up your site trips and receipts.',
                                style: AppType.body
                                    .copyWith(color: AppColor.inkMuted),
                              ),
                              const SizedBox(height: 20),
                              ConstrainedBox(
                                key: const ValueKey('sign-in-apple'),
                                constraints:
                                    const BoxConstraints(minHeight: 52),
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.deepNavy,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 16),
                                    disabledBackgroundColor: AppColors.deepNavy
                                        .withValues(alpha: 0.6),
                                    disabledForegroundColor:
                                        Colors.white.withValues(alpha: 0.6),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(14)),
                                    elevation: 0,
                                  ),
                                  onPressed: _isSigningInApple ||
                                          _isSigningInGoogle
                                      ? null
                                      : () async {
                                          HapticFeedback.mediumImpact();
                                          setState(
                                              () => _isSigningInApple = true);
                                          final appState =
                                              context.read<AppState>();
                                          bool navigatedOptimistically = false;

                                          final authRes =
                                              await appState.signInWithApple(
                                            onLocalSuccess: (optimisticUser) {
                                              navigatedOptimistically = true;
                                              if (mounted) {
                                                setState(() =>
                                                    _isSigningInApple = false);
                                                _onAuthSuccess(
                                                    context, appState);
                                              }
                                            },
                                          );
                                          if (!mounted ||
                                              navigatedOptimistically) {
                                            return;
                                          }
                                          setState(
                                              () => _isSigningInApple = false);

                                          if (authRes.success) {
                                            if (!navigatedOptimistically &&
                                                authRes.user != null &&
                                                context.mounted) {
                                              _onAuthSuccess(context, appState);
                                            }
                                          } else if (context.mounted &&
                                              !_isIgnorable(
                                                  authRes.errorMessage)) {
                                            _showErrorDialog(context,
                                                authRes.errorMessage ?? '');
                                          }
                                        },
                                  child: AdaptiveRow(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (_isSigningInApple)
                                        const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                                    Colors.white),
                                          ),
                                        )
                                      else
                                        SvgPicture.asset(
                                          'apple.svg',
                                          width: 18,
                                          height: 18,
                                          colorFilter: const ColorFilter.mode(
                                              Colors.white, BlendMode.srcIn),
                                        ),
                                      const SizedBox(width: 10),
                                      Flexible(
                                          child: Text(
                                        _isSigningInApple
                                            ? 'Connecting Apple...'
                                            : 'Continue with Apple',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 16,
                                          letterSpacing: -0.2,
                                        ),
                                      )),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 52),
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: AppColor.surface,
                                    foregroundColor: AppColor.ink,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 16),
                                    side: const BorderSide(
                                        color: AppColor.line, width: 1.1),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(14)),
                                    elevation: 0,
                                  ),
                                  onPressed: _isSigningInApple ||
                                          _isSigningInGoogle
                                      ? null
                                      : () async {
                                          HapticFeedback.mediumImpact();
                                          setState(
                                              () => _isSigningInGoogle = true);
                                          final appState =
                                              context.read<AppState>();
                                          bool navigatedOptimistically = false;

                                          final authRes =
                                              await appState.signInWithGoogle(
                                            onLocalSuccess: (optimisticUser) {
                                              navigatedOptimistically = true;
                                              if (mounted) {
                                                setState(() =>
                                                    _isSigningInGoogle = false);
                                                _onAuthSuccess(
                                                    context, appState);
                                              }
                                            },
                                          );
                                          if (!mounted ||
                                              navigatedOptimistically) {
                                            return;
                                          }
                                          setState(
                                              () => _isSigningInGoogle = false);

                                          if (authRes.success) {
                                            if (!navigatedOptimistically &&
                                                authRes.user != null &&
                                                context.mounted) {
                                              _onAuthSuccess(context, appState);
                                            }
                                          } else if (context.mounted &&
                                              !_isIgnorable(
                                                  authRes.errorMessage)) {
                                            _showErrorDialog(context,
                                                authRes.errorMessage ?? '');
                                          }
                                        },
                                  child: AdaptiveRow(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (_isSigningInGoogle)
                                        const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                                    AppColor.ink),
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
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 16,
                                          letterSpacing: -0.2,
                                          color: AppColor.ink,
                                        ),
                                      )),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Divider(height: 1, color: AppColor.line),
                              const SizedBox(height: 4),
                              TextButton(
                                onPressed: _isBusy ? null : _showGuestOptions,
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColor.ink,
                                  minimumSize: const Size(48, 48),
                                ),
                                child: const Text('Continue without an account',
                                    textAlign: TextAlign.center),
                              ),
                              Text('Your records stay on this device.',
                                  textAlign: TextAlign.center,
                                  style: AppType.secondary
                                      .copyWith(color: AppColor.inkMuted)),
                              const SizedBox(height: 16),
                              const Text('By continuing, you agree to our',
                                  textAlign: TextAlign.center,
                                  style: AppType.secondary),
                              Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                children: [
                                  _legalLink(
                                      'Terms of Service', LegalTab.terms),
                                  _legalLink(
                                      'Privacy Policy', LegalTab.privacy),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _buildHeader(BuildContext context) => Row(
        children: [
          if (Navigator.of(context).canPop())
            IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              color: AppColor.ink,
              onPressed:
                  _isBusy ? null : () => Navigator.of(context).maybePop(),
              icon: const BackButtonIcon(),
            ),
          const KiloClaimBrandMark(size: 28),
          const SizedBox(width: 8),
          const Expanded(child: Text('KiloClaim', style: AppType.section)),
        ],
      );

  void _showGuestOptions() {
    if (_isBusy) return;
    _showEntrySheet(
      title: 'Start on this device',
      description:
          'Your records are saved on this device only. They cannot be recovered if it is lost or the app is deleted. You can sign in later to add backup.',
      action: 'Continue on this device',
      onContinue: () => _handleContinueAsGuest(context),
    );
  }

  void _showEntrySheet(
      {required String title,
      required String description,
      required String action,
      VoidCallback? onContinue}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColor.canvas,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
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
    if (raw == null) return 'Unable to sign in right now. Please try again.';
    final lower = raw.toLowerCase();
    if (lower.contains('1000') || lower.contains('unknown')) {
      return 'Apple Sign In is unavailable on this device. Please ensure you are signed into an Apple ID in device Settings.';
    }
    if (lower.contains('network') ||
        lower.contains('socket') ||
        lower.contains('timeout')) {
      return 'Unable to connect to server. Please check your internet connection.';
    }
    return 'Unable to complete sign in. Please try again or use another option.';
  }

  void _showErrorDialog(BuildContext context, String message) {
    showAdaptiveDialog(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: const Text('Sign In Issue'),
        content: Text(_cleanErrorMessage(message)),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _showGuestOptions();
            },
            child: const Text(
              'Continue as Guest',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColor.brand,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Try Again',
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

class _BackupIllustration extends StatelessWidget {
  const _BackupIllustration();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColor.brandTint,
          borderRadius: BorderRadius.circular(24),
        ),
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 240,
              height: 152,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: 14,
                    top: 24,
                    child:
                        _BackupRecord(icon: Icons.route_outlined, angle: -.16),
                  ),
                  Positioned(
                    right: 14,
                    top: 24,
                    child: _BackupRecord(
                        icon: Icons.receipt_long_outlined, angle: .16),
                  ),
                  Positioned(
                    bottom: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColor.surfaceNavy,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(14),
                        child: Icon(Icons.cloud_upload_outlined,
                            size: 28, color: AppColor.onNavy),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BackupRecord extends StatelessWidget {
  const _BackupRecord({required this.icon, required this.angle});

  final IconData icon;
  final double angle;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: angle,
      child: Container(
        width: 94,
        height: 94,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColor.surface,
          border: Border.all(color: AppColor.line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(icon, size: 34, color: AppColor.brand),
      ),
    );
  }
}

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/constants/app_constants.dart';
import 'core/layout/app_text_scale.dart';
import 'core/theme/app_motion.dart';
import 'core/theme/app_theme.dart';
import 'state/app_state.dart';
import 'ui/screens/launch/launch_splash_screen.dart';
import 'ui/screens/launch/launch_reveal.dart';
import 'ui/screens/onboarding/onboarding_flow_screen.dart';
import 'ui/screens/home/main_scaffold_screen.dart';

@visibleForTesting
Future<void> bootstrapApp(
  AppState appState, {
  Future<void> Function()? initSupabase,
  Duration authGraceTimeout = const Duration(milliseconds: 600),
}) async {
  var supabaseDone = false;
  final supabaseFuture = (initSupabase ??
          () => Supabase.initialize(
                url: AppConstants.supabaseUrl,
                publishableKey: AppConstants.supabaseAnonKey,
              ))()
      .timeout(const Duration(seconds: 4))
      .then((_) async {
        supabaseDone = true;
        await appState.attachSupabaseAuth();
      })
      .catchError((Object e) {
        supabaseDone = true;
        debugPrint(
            '[KiloClaim] Offline Launch: Supabase unreachable ($e). Operating in offline-first mode.');
      });

  await appState.init();

  if (supabaseDone || appState.hasVehicle || appState.isGuestMode) {
    return;
  }

  await Future.any<void>([
    supabaseFuture,
    Future<void>.delayed(authGraceTimeout),
  ]);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {
      // Some desktop/test embedders do not implement edge-to-edge UI mode.
    }
  }
  final appState = AppState();
  await bootstrapApp(appState);
  runApp(
    ChangeNotifierProvider<AppState>.value(
      value: appState,
      child: const KiloClaimApp(),
    ),
  );
}

class KiloClaimApp extends StatefulWidget {
  final bool showLaunchSplash;
  final Future<void> Function()? bootstrap;

  const KiloClaimApp({
    super.key,
    this.showLaunchSplash = false,
    this.bootstrap,
  });

  @override
  State<KiloClaimApp> createState() => _KiloClaimAppState();
}

class _KiloClaimAppState extends State<KiloClaimApp> {
  late bool _showingSplash = widget.showLaunchSplash;

  Widget _resolveRootScreen(AppState appState) {
    if (appState.hasVehicle) {
      return const MainScaffoldScreen();
    }
    if (appState.hasSeenOnboarding) {
      return const OnboardingFlowScreen(initialStep: 1);
    }
    return const OnboardingFlowScreen(initialStep: 0);
  }

  Widget _buildHome(BuildContext context) {
    final child = _showingSplash
        ? LaunchSplashScreen(
            key: const ValueKey('launch-splash'),
            bootstrap: widget.bootstrap,
            onComplete: () {
              if (mounted) setState(() => _showingSplash = false);
            },
          )
        : Consumer<AppState>(
            key: const ValueKey('root-screen'),
            builder: (context, appState, _) => _resolveRootScreen(appState),
          );

    if (!widget.showLaunchSplash) {
      if (kIsWeb ||
          (defaultTargetPlatform != TargetPlatform.android &&
              defaultTargetPlatform != TargetPlatform.iOS)) {
        return child;
      }
      return LaunchReveal(child: child);
    }

    return AnimatedSwitcher(
      duration: AppMotion.respecting(context, AppMotion.enter),
      switchInCurve: AppMotion.enterCurve,
      switchOutCurve: AppMotion.enterCurve,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KiloClaim',
      debugShowCheckedModeBanner: false,
      locale: const Locale('en', 'AU'),
      supportedLocales: const [
        Locale('en', 'AU'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light,
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          ),
          child: MediaQuery(
            data: mediaQuery.copyWith(
              textScaler: AppTextScale.clamp(mediaQuery.textScaler),
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      onGenerateRoute: (settings) {
        return MaterialPageRoute(
          builder: (context) => Consumer<AppState>(
            builder: (context, appState, _) => _resolveRootScreen(appState),
          ),
          settings: settings,
        );
      },
      home: Builder(builder: _buildHome),
    );
  }
}

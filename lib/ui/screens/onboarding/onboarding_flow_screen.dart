import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../state/app_state.dart';
import '../home/main_scaffold_screen.dart';
import '../vehicle/vehicle_setup_flow.dart';
import 'onboarding_slides_screen.dart';

class OnboardingFlowScreen extends StatefulWidget {
  final int initialStep;
  const OnboardingFlowScreen({super.key, this.initialStep = 0});

  @override
  State<OnboardingFlowScreen> createState() => _OnboardingFlowScreenState();
}

class _OnboardingFlowScreenState extends State<OnboardingFlowScreen> {
  late int _currentStep;

  @override
  void initState() {
    super.initState();
    _currentStep = widget.initialStep;
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();

    if (appState.hasVehicle) {
      return const MainScaffoldScreen();
    }

    if (_currentStep == 0) {
      return OnboardingSlidesScreen(onComplete: () {
        if (!appState.isAuthenticated && !appState.isGuestMode) {
          appState.setGuestMode(true);
        }
        setState(() => _currentStep = 1);
        unawaited(appState.completeOnboarding());
      });
    }

    return VehicleSetupFlow(
      allowDeferredTaxMethod: true,
      includeBluetoothSetup: false,
      onCancel: () {
        setState(() => _currentStep = 0);
      },
      onVehicleCreated: (vehicle) async {
        if (!appState.isAuthenticated && !appState.isGuestMode) {
          appState.setGuestMode(true);
        }
        await appState.completeOnboarding();
        await appState.addVehicle(vehicle);
      },
    );
  }
}

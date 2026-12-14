import '../../widgets/adaptive_row.dart';
import 'dart:async';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_constants.dart';
import '../../../data/models/vehicle.dart';
import '../../../services/tracking/geocoding_service.dart';
import '../../../services/tracking/hardware_bluetooth_service.dart';
import '../../../services/vehicle/australian_vehicle_catalog.dart';
import '../../../state/app_state.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/tactile_primary_button.dart';
import '../../../core/layout/app_text_scale.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/vehicle/vehicle_classification_engine.dart';
import '../../widgets/layout/adaptive_action_page.dart';
import 'widgets/manual_vehicle_entry_sheet.dart';
import 'widgets/tax_option_card.dart';

enum VehicleSetupStage {
  searchAndSelect, // Step 1: Smart Search & Popular List
  confirmVehicle, // Step 2: Confirmation card & Optional Rego / Odo
  taxMethod, // Step 3: Choose Tax Method
  bluetoothLink, // Step 4: Optional Car Bluetooth auto-detect link
}

/// Standalone & Reusable Vehicle Setup Flow
/// Faithfully implementing the ChatGPT specifications:
/// Search / Popular Select -> Confirm Vehicle & Optional Rego -> Tax Method
class VehicleSetupFlow extends StatefulWidget {
  final Function(Vehicle) onVehicleCreated;
  final VoidCallback? onCancel;
  final VehicleSetupStage initialStage;
  final bool includeBluetoothSetup;
  final AustralianVehicleCatalogEntry? initialVehicle;
  final ImagePicker? imagePicker;
  final AtoTaxRule? taxRule;

  const VehicleSetupFlow({
    super.key,
    required this.onVehicleCreated,
    this.onCancel,
    this.includeBluetoothSetup = true,
    this.initialStage = VehicleSetupStage.searchAndSelect,
    this.initialVehicle,
    this.imagePicker,
    this.taxRule,
  });

  @override
  State<VehicleSetupFlow> createState() => _VehicleSetupFlowState();
}

class _VehicleSetupFlowState extends State<VehicleSetupFlow> {
  late VehicleSetupStage _stage = widget.initialStage;

  final _searchController = TextEditingController();
  final _regoController = TextEditingController();
  final _odometerController = TextEditingController();
  String? _regoError;
  String? _odometerError;
  String? _selectedState = 'NSW';
  late AustralianVehicleCatalogEntry _selectedVehicle = widget.initialVehicle ??
      AustralianVehicleCatalog.popularTradieVehicles.first;
  bool _isSearching = false;
  bool _searchPending = false;
  List<AustralianVehicleCatalogEntry> _searchResults = [];

  late final ImagePicker _imagePicker = widget.imagePicker ?? ImagePicker();
  String? _startOdometerPhotoPath;
  String? _startOdometerImageHash;
  DateTime? _startOdometerVerifiedAt;

  Future<void> _pickOdometerPhoto() async {
    HapticFeedback.lightImpact();
    try {
      final photo = await _imagePicker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (photo != null) {
        Uint8List bytes;
        try {
          bytes = await photo.readAsBytes();
        } catch (_) {
          bytes = Uint8List.fromList(photo.path.codeUnits);
        }
        final hash = sha256.convert(bytes).toString();
        setState(() {
          _startOdometerPhotoPath = photo.path;
          _startOdometerImageHash = hash;
          _startOdometerVerifiedAt = DateTime.now();
        });
      }
    } catch (_) {
    }
  }

  void _removeOdometerPhoto() {
    HapticFeedback.lightImpact();
    setState(() {
      _startOdometerPhotoPath = null;
      _startOdometerImageHash = null;
      _startOdometerVerifiedAt = null;
    });
  }

  TaxMethod _selectedTaxMethod = TaxMethod.logbook;
  bool _autoCompareBoth = true;
  bool _hasChosenTaxMethod = true;
  bool _isOverOneTonnePayload = false;

  String? _selectedBluetoothDevice;
  StreamSubscription<List<HardwareBluetoothDevice>>? _btScanSub;
  List<HardwareBluetoothDevice> _discoveredDevices = [];
  bool _isBtScanning = false;

  Vehicle _buildPreviewVehicle() => Vehicle(
        id: 'preview',
        make: _selectedVehicle.make,
        model: _selectedVehicle.model,
        vehicleType: _selectedVehicle.vehicleType,
        payloadKg: _selectedVehicle.vehicleType == VehicleType.ute &&
                _isOverOneTonnePayload
            ? VehicleClassificationEngine.maxCarPayloadKg
            : null,
      );

  void _syncTaxMethodDefaultsForVehicle() {
    final previewVehicle = _buildPreviewVehicle();
    final isCar =
        VehicleClassificationEngine.isCarForTaxPurposes(previewVehicle);
    if (isCar) {
      _selectedTaxMethod = TaxMethod.logbook;
      _autoCompareBoth = true;
      _hasChosenTaxMethod = true;
    } else {
      _selectedTaxMethod = TaxMethod.actualExpenses;
      _autoCompareBoth = false;
      _hasChosenTaxMethod = true;
    }
  }

  @override
  void initState() {
    super.initState();
    _syncTaxMethodDefaultsForVehicle();
    _searchResults = AustralianVehicleCatalog.popularTradieVehicles;
    _searchController.addListener(_onSearchChanged);
    _autoDetectState();
    if (_stage == VehicleSetupStage.bluetoothLink) {
      _startBluetoothScan();
    }
  }

  void _startBluetoothScan() {
    setState(() {
      _isBtScanning = true;
    });

    _btScanSub?.cancel();
    _btScanSub = HardwareBluetoothService()
        .continuousRadarStream(preferredVehicleMake: _selectedVehicle.make)
        .listen(
      (devices) {
        if (mounted) {
          setState(() {
            _discoveredDevices = devices;
            if (_selectedBluetoothDevice == null && devices.isNotEmpty) {
              final first = devices.first;
              if (HardwareBluetoothService()
                  .isRecommendedForVehicle(first, _selectedVehicle.make)) {
                _selectedBluetoothDevice = first.name;
              }
            }
          });
        }
      },
      onDone: () {
        if (mounted) {
          setState(() {
            _isBtScanning = false;
          });
        }
      },
      onError: (err) {
        if (mounted) {
          setState(() {
            _isBtScanning = false;
          });
        }
      },
    );
  }

  Future<void> _autoDetectState() async {
    if (_selectedState != null) return;
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse) {
        final pos = await Geolocator.getLastKnownPosition() ??
            await Geolocator.getCurrentPosition(
              locationSettings:
                  const LocationSettings(timeLimit: Duration(seconds: 2)),
            );
        final detected =
            GeocodingService.stateFromCoordinates(pos.latitude, pos.longitude);
        if (mounted && _selectedState == null) {
          setState(() {
            _selectedState = detected;
          });
          return;
        }
      }
    } catch (e, stack) {
      debugPrint(
          '[VehicleSetupFlow] Warning detecting state from GPS location: $e\n$stack');
    }
  }

  void _onSearchChanged() {
    final q = _searchController.text.trim();
    if (q.isEmpty) {
      setState(() {
        _isSearching = false;
        _searchPending = false;
        _searchResults = AustralianVehicleCatalog.popularTradieVehicles;
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _searchPending = true;
      _searchResults = [];
    });
    AustralianVehicleCatalog.searchAsync(q).then((results) {
      if (mounted && _searchController.text.trim() == q) {
        setState(() {
          _searchResults = results;
          _searchPending = false;
        });
      }
    });
  }

  void _selectVehicle(AustralianVehicleCatalogEntry vehicle) {
    HapticFeedback.mediumImpact();
    _regoController.clear();
    _odometerController.clear();
    setState(() {
      _selectedVehicle = vehicle;
      _isOverOneTonnePayload = false;
      _syncTaxMethodDefaultsForVehicle();
      _selectedState = 'NSW';
      _regoError = null;
      _odometerError = null;
      _stage = VehicleSetupStage.confirmVehicle;
    });
  }

  @override
  void dispose() {
    _btScanSub?.cancel();
    HardwareBluetoothService().stopScan();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _regoController.dispose();
    _odometerController.dispose();
    super.dispose();
  }

  void _finishVehicleCreation() {
    _btScanSub?.cancel();
    HardwareBluetoothService().stopScan();
    HapticFeedback.heavyImpact();

    final odo =
        double.tryParse(_odometerController.text.replaceAll(',', '').trim()) ??
            0.0;
    final cleanPlateText = _regoController.text.trim().toUpperCase();
    final rego = cleanPlateText.isNotEmpty
        ? (_selectedState != null
            ? '$cleanPlateText ($_selectedState)'
            : cleanPlateText)
        : '';

    final modelName = _selectedVehicle.model;

    final created = Vehicle(
      id: 'vehicle_${DateTime.now().millisecondsSinceEpoch}',
      make: _selectedVehicle.make,
      model: modelName,
      regoPlate: rego,
      initialOdometer: odo,
      payloadKg: _selectedVehicle.vehicleType == VehicleType.ute &&
              _isOverOneTonnePayload
          ? VehicleClassificationEngine.maxCarPayloadKg
          : null,
      vehicleType: _selectedVehicle.vehicleType,
      taxMethod: _selectedTaxMethod,
      autoCompareBoth:
          _selectedTaxMethod == TaxMethod.logbook && _autoCompareBoth,
      logbookStartDate: null,
      bluetoothDeviceName: _selectedBluetoothDevice,
      startOdometerPhotoPath: _startOdometerPhotoPath,
      startOdometerImageHash: _startOdometerImageHash,
      startOdometerVerifiedAt: _startOdometerVerifiedAt,
    );

    widget.onVehicleCreated(created);
  }

  void _showManualVehicleEntryDialog() {
    AppBottomSheet.show(
      context,
      backgroundColor: AppColor.surface,
      builder: (ctx) => ManualVehicleEntrySheet(
        onSubmitted: (make, model, type) {
          Navigator.of(context).pop();
          _regoController.clear();
          _odometerController.clear();
          setState(() {
            _selectedVehicle = AustralianVehicleCatalogEntry(
              make: make,
              model: model,
              year: null,
              vehicleType: type,
              fuelType: 'Diesel',
            );
            _isOverOneTonnePayload = false;
            _syncTaxMethodDefaultsForVehicle();
            _selectedState = 'NSW';
            _regoError = null;
            _odometerError = null;
            _stage = VehicleSetupStage.confirmVehicle;
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (_stage) {
      case VehicleSetupStage.searchAndSelect:
        return _buildSearchAndSelectView();
      case VehicleSetupStage.confirmVehicle:
        return _buildConfirmVehicleView();
      case VehicleSetupStage.taxMethod:
        return _buildTaxMethodView();
      case VehicleSetupStage.bluetoothLink:
        return _buildBluetoothLinkView();
    }
  }

  Widget _buildSearchAndSelectView() {
    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      centerWhenFits: false,
      appBar: AppBar(
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: widget.onCancel != null
            ? IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close_rounded, color: AppColor.ink),
                onPressed: widget.onCancel,
              )
            : null,
      ),
      bodyBuilder: (context, budget) => Padding(
        padding: EdgeInsets.fromLTRB(
          S.xl,
          budget.isCompact ? S.xs : S.sm,
          S.xl,
          S.xxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DisplayTextClamp(
              child: Text(
                'Choose your vehicle',
                style: AppType.title.copyWith(
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.5,
                ),
              ),
            ),
            SizedBox(height: budget.isCompact ? S.lg : S.xl),
            TextField(
              controller: _searchController,
              cursorColor: AppColor.ink,
              decoration: InputDecoration(
                hintText: 'Search make or model',
                hintStyle: AppType.body.copyWith(color: AppColor.inkSubtle),
                prefixIcon: const Icon(LucideIcons.search,
                    size: 18, color: AppColor.inkSubtle),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear,
                            size: 16, color: AppColor.inkSubtle),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _isSearching = false);
                        },
                      )
                    : null,
                filled: true,
                fillColor: AppColor.surface,
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: S.lg, vertical: 14),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColor.line)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColor.line)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                        const BorderSide(color: AppColor.ink, width: 1.2)),
              ),
            ),
            SizedBox(height: budget.isCompact ? S.lg : S.xl),
            if (_isSearching) ...[
              Text(
                'Search results',
                style: AppType.secondary.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColor.ink,
                ),
              ),
              const SizedBox(height: S.sm),
              if (_searchPending)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: S.lg),
                  child: Semantics(
                    liveRegion: true,
                    child: const Text('Finding matching vehicles…'),
                  ),
                )
              else if (_searchResults.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: S.lg),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      'No matching vehicles. Try another make or model, or enter yours manually below.',
                      style: AppType.body.copyWith(color: AppColor.inkSubtle),
                    ),
                  ),
                )
              else
                Material(
                  color: AppColor.surface,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColor.line),
                  ),
                  child: ListView.separated(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _searchResults.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: AppColor.hairline),
                    itemBuilder: (ctx, idx) {
                      final item = _searchResults[idx];
                      return ListTile(
                        title: Text(
                          '${item.make} ${item.model}',
                          style: AppType.cardTitle
                              .copyWith(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          item.vehicleType.displayName,
                          style: AppType.secondary
                              .copyWith(color: AppColor.inkSubtle),
                        ),
                        trailing: const Icon(LucideIcons.chevronRight,
                            size: 16, color: AppColor.inkSubtle),
                        onTap: () => _selectVehicle(item),
                      );
                    },
                  ),
                ),
            ] else ...[
              Text(
                'Common work vehicles',
                style: AppType.secondary.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                  color: AppColor.ink,
                ),
              ),
              const SizedBox(height: S.sm),
              Material(
                color: AppColor.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: R.cardR,
                  side: const BorderSide(color: AppColor.line),
                ),
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount:
                      AustralianVehicleCatalog.popularTradieVehicles.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: AppColor.hairline),
                  itemBuilder: (ctx, idx) {
                    final item =
                        AustralianVehicleCatalog.popularTradieVehicles[idx];
                    return ListTile(
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: S.lg),
                      title: Text(
                        '${item.make} ${item.model}',
                        style: AppType.cardTitle.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: S.xxs),
                        child: Text(
                          item.vehicleType.displayName,
                          style: AppType.secondary
                              .copyWith(color: AppColor.inkSubtle),
                        ),
                      ),
                      trailing: const Icon(LucideIcons.chevronRight,
                          size: 18, color: AppColor.inkSubtle),
                      onTap: () => _selectVehicle(item),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: S.md),
            OutlinedButton.icon(
              onPressed: _showManualVehicleEntryDialog,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: AppColor.ink,
                side: const BorderSide(color: AppColor.line),
                alignment: Alignment.centerLeft,
              ),
              icon: const Icon(LucideIcons.plus, size: 20),
              label: const Text('Enter vehicle manually'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfirmVehicleView() {
    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      centerWhenFits: false,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              size: 18, color: AppColor.ink),
          onPressed: () => setState(() {
            _regoError = null;
            _odometerError = null;
            _stage = VehicleSetupStage.searchAndSelect;
          }),
        ),
        title: Text(
          'Check vehicle details',
          style: AppType.cardTitle.copyWith(fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
      ),
      bottomAction: TactilePrimaryButton(
        label: 'Save and continue',
        trailingIcon: LucideIcons.arrowRight,
        onPressed: () {
          final cleanPlate = _regoController.text
              .replaceAll(RegExp(r'\s+'), '')
              .toUpperCase();

          if (cleanPlate.isNotEmpty &&
              !RegExp(r'^[A-Z0-9]+$').hasMatch(cleanPlate)) {
            HapticFeedback.heavyImpact();
            setState(() => _regoError = 'Use only letters and numbers.');
            return;
          }
          if (cleanPlate.isNotEmpty &&
              (cleanPlate.length < 2 || cleanPlate.length > 7)) {
            HapticFeedback.heavyImpact();
            setState(() => _regoError =
                'Australian plates must be 2 to 7 characters.');
            return;
          }

          final rawOdo = _odometerController.text.replaceAll(',', '').trim();
          if (rawOdo.isNotEmpty) {
            final parsed = double.tryParse(rawOdo);
            if (parsed == null || parsed <= 0) {
              HapticFeedback.heavyImpact();
              setState(
                  () => _odometerError = 'Enter a valid odometer reading.');
              return;
            }
            if (parsed > 1500000) {
              HapticFeedback.heavyImpact();
              setState(() => _odometerError =
                  'Odometer reading cannot exceed 1,500,000 km.');
              return;
            }
          }

          HapticFeedback.mediumImpact();
          setState(() {
            _regoError = null;
            _odometerError = null;
            _stage = VehicleSetupStage.taxMethod;
          });
        },
      ),
      bodyBuilder: (context, budget) => Padding(
        padding: EdgeInsets.fromLTRB(
          S.xl,
          budget.isCompact ? S.xs : S.sm,
          S.xl,
          S.xxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                color: AppColor.surface,
                borderRadius: R.cardR,
                border: Border.all(color: AppColor.line, width: 1.2),
                boxShadow: const [
                  BoxShadow(
                    color: AppColor.scrimSoft,
                    blurRadius: 12,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(
                  vertical: 14, horizontal: S.lg),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColor.ink,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _selectedVehicle.vehicleType.iconData,
                      size: 22,
                      color: AppColor.surface,
                    ),
                  ),
                  const SizedBox(width: S.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DisplayTextClamp(
                          child: Text(
                            '${_selectedVehicle.make} ${_selectedVehicle.model}',
                            style: AppType.bodyStrong.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _selectedVehicle.vehicleType.displayName,
                          style: AppType.secondary.copyWith(
                            color: AppColor.inkMuted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: S.sm, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColor.brandTint,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: AppColor.brand.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      'ATO LOGBOOK',
                      style: AppType.eyebrow.copyWith(
                        letterSpacing: 0.5,
                        color: AppColor.brand,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: budget.isCompact ? S.md : S.lg),
            Container(
              decoration: BoxDecoration(
                color: AppColor.surface,
                borderRadius: R.cardR,
                border: Border.all(color: AppColor.line, width: 1.2),
                boxShadow: const [
                  BoxShadow(
                    color: AppColor.scrimSoft,
                    blurRadius: 12,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(S.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Vehicle details',
                    style: AppType.bodyStrong.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Number plate',
                  style: AppType.secondary.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColor.ink,
                  ),
                ),
                const SizedBox(height: 7),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _regoController,
                  builder: (context, regoVal, _) {
                    final hasPlate = regoVal.text.isNotEmpty;
                    return IntrinsicHeight(
                      child: AdaptiveRow(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PopupMenuButton<String>(
                            initialValue: _selectedState,
                            tooltip: 'Select state',
                            onSelected: (state) {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedState = state);
                            },
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: const BorderSide(color: AppColor.line),
                            ),
                            color: AppColor.surface,
                            elevation: 4,
                            itemBuilder: (context) {
                              return AustralianVehicleCatalog.states.map((st) {
                                return PopupMenuItem<String>(
                                  value: st,
                                  height: 38,
                                  child: AdaptiveRow(
                                    children: [
                                      Text(
                                        st,
                                        style: AppType.secondary.copyWith(
                                          fontWeight: _selectedState == st
                                              ? FontWeight.w800
                                              : FontWeight.w500,
                                          color: AppColor.ink,
                                        ),
                                      ),
                                      if (_selectedState == st) ...[
                                        const Spacer(),
                                        const Icon(LucideIcons.check,
                                            size: 14, color: AppColor.brand),
                                      ],
                                    ],
                                  ),
                                );
                              }).toList();
                            },
                            child: Container(
                              constraints: const BoxConstraints(minWidth: 74),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: S.md, vertical: 14),
                              decoration: BoxDecoration(
                                color: AppColor.surfaceSunken,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppColor.line,
                                  width: 1.0,
                                ),
                              ),
                              child: AdaptiveRow(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    _selectedState ?? 'NSW',
                                    style: AppType.secondary.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColor.ink,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  const Icon(
                                    LucideIcons.chevronDown,
                                    size: 13,
                                    color: AppColor.inkMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: AppColor.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _regoError != null
                                      ? AppColor.critical
                                      : (hasPlate
                                          ? AppColor.ink
                                          : AppColor.line),
                                  width: _regoError != null || hasPlate
                                      ? 1.4
                                      : 1.0,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _regoController,
                                      textCapitalization:
                                          TextCapitalization.characters,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.allow(
                                            RegExp('[A-Za-z0-9]')),
                                        LengthLimitingTextInputFormatter(7),
                                        TextInputFormatter.withFunction(
                                          (oldValue, newValue) =>
                                              newValue.copyWith(
                                            text: newValue.text.toUpperCase(),
                                          ),
                                        ),
                                      ],
                                      cursorColor: AppColor.ink,
                                      onChanged: (_) {
                                        if (_regoError != null) {
                                          setState(() => _regoError = null);
                                        }
                                      },
                                      style: AppType.cardTitle.copyWith(
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.0,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: 'e.g. CQ84YK',
                                        hintStyle: AppType.body.copyWith(
                                          color: AppColor.inkSubtle,
                                          letterSpacing: 0.5,
                                        ),
                                        filled: false,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 14, vertical: 14),
                                        border: InputBorder.none,
                                      ),
                                    ),
                                  ),
                                  if (hasPlate)
                                    IconButton(
                                      icon: const Icon(Icons.clear,
                                          size: 16, color: AppColor.inkSubtle),
                                      onPressed: () => _regoController.clear(),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                if (_regoError != null) ...[
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: AdaptiveRow(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(LucideIcons.circleAlert,
                            size: 14, color: AppColor.critical),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _regoError!,
                            style: AppType.secondary.copyWith(
                              color: AppColor.critical,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Text(
                  'Opening odometer',
                  style: AppType.secondary.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColor.ink,
                  ),
                ),
                const SizedBox(height: 7),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _odometerController,
                  builder: (context, odoVal, _) {
                    final hasOdo = odoVal.text.isNotEmpty;
                    return Container(
                      decoration: BoxDecoration(
                        color: AppColor.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _odometerError != null
                              ? AppColor.critical
                              : (hasOdo ? AppColor.ink : AppColor.line),
                          width: _odometerError != null || hasOdo ? 1.4 : 1.0,
                        ),
                      ),
                      child: TextField(
                        controller: _odometerController,
                        cursorColor: AppColor.ink,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          _ThousandsSeparatorInputFormatter(),
                        ],
                        onChanged: (_) {
                          if (_odometerError != null) {
                            setState(() => _odometerError = null);
                          }
                        },
                        style: AppType.cardNumeric.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        decoration: InputDecoration(
                          hintText: '0',
                          hintStyle: AppType.numericHint(
                            AppType.cardNumeric.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          prefixIcon: const Icon(LucideIcons.gauge,
                              size: 17, color: AppColor.inkSubtle),
                          suffixText: 'km',
                          suffixStyle: AppType.secondary.copyWith(
                            color: AppColor.inkSubtle,
                            fontWeight: FontWeight.w600,
                          ),
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 14),
                          border: InputBorder.none,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 5),
                Text(
                  'Required for your 12-week logbook. Can be updated before export.',
                  style: AppType.eyebrow.copyWith(
                    color: AppColor.inkSubtle,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: S.sm),
                if (_startOdometerPhotoPath == null)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const Key('add_odometer_photo_button'),
                      onPressed: _pickOdometerPhoto,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColor.ink,
                        backgroundColor: AppColor.surfaceSunken,
                        side: const BorderSide(color: AppColor.line),
                        shape: RoundedRectangleBorder(borderRadius: R.controlR),
                        minimumSize: const Size(48, 46),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                      ),
                      icon: const Icon(LucideIcons.camera,
                          size: 17, color: AppColor.brand),
                      label: Text(
                        'Add odometer photo proof (Optional)',
                        style: AppType.secondary.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColor.ink,
                        ),
                      ),
                    ),
                  )
                else
                  Container(
                    key: const Key('odometer_photo_attached_card'),
                    padding: const EdgeInsets.symmetric(
                        horizontal: S.md, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColor.positiveTint,
                      borderRadius: R.controlR,
                      border: Border.all(color: AppColor.positive),
                    ),
                    child: Row(
                      children: [
                        const Icon(LucideIcons.circleCheck,
                            size: 18, color: AppColor.positiveStrong),
                        const SizedBox(width: S.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Odometer photo attached',
                                style: AppType.secondary.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColor.positiveStrong,
                                ),
                              ),
                              if (_startOdometerImageHash != null)
                                Text(
                                  'SHA-256: ${_startOdometerImageHash!.substring(0, 16)}...',
                                  style: AppType.eyebrow.copyWith(
                                    fontFamily: 'monospace',
                                    color: AppColor.inkMuted,
                                    letterSpacing: 0,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const Key('remove_odometer_photo_button'),
                          icon: const Icon(LucideIcons.x,
                              size: 16, color: AppColor.inkSubtle),
                          onPressed: _removeOdometerPhoto,
                          tooltip: 'Remove photo',
                          constraints: const BoxConstraints(
                              minWidth: 48, minHeight: 48),
                        ),
                      ],
                    ),
                  ),
                if (_odometerError != null) ...[
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: AdaptiveRow(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(LucideIcons.circleAlert,
                            size: 14, color: AppColor.critical),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _odometerError!,
                            style: AppType.secondary.copyWith(
                              color: AppColor.critical,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            ),
            const SizedBox(height: S.lg),
            Center(
              child: TextButton(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  setState(() {
                    _regoError = null;
                    _odometerError = null;
                    _stage = VehicleSetupStage.taxMethod;
                  });
                },
                style: TextButton.styleFrom(
                  foregroundColor: AppColor.inkSubtle,
                  padding:
                      const EdgeInsets.symmetric(horizontal: S.lg, vertical: S.sm),
                ),
                child: Text(
                  "I'll add plate & odometer later",
                  style: AppType.secondary.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColor.inkSubtle,
                  ),
                ),
              ),
            ),
            const SizedBox(height: S.xs),
            AdaptiveRow(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(LucideIcons.shieldCheck,
                    size: 13, color: AppColor.positive),
                const SizedBox(width: 5.5),
                Text(
                  'Saved on this device',
                  style: AppType.eyebrow.copyWith(
                    fontWeight: FontWeight.w500,
                    color: AppColor.inkSubtle,
                    letterSpacing: 0,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  AtoTaxRule _resolveTaxRule(BuildContext context) {
    if (widget.taxRule != null) return widget.taxRule!;
    try {
      return Provider.of<AppState>(context).activeTaxRule;
    } on ProviderNotFoundException {
      return AppConstants.activeTaxRule;
    }
  }

  static String _formatWholeNumber(double value) {
    final digits = value.round().toString();
    return digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
  }

  Widget _buildTaxMethodView() {
    final taxRule = _resolveTaxRule(context);
    final rateCents = (taxRule.centsPerKmRate * 100).round();
    final maxKmText = _formatWholeNumber(taxRule.centsPerKmMaxKm);
    final maxClaimText = _formatWholeNumber(taxRule.maxCentsPerKmClaim);
    final logbookWeeks = taxRule.logbookMinWeeks;
    final logbookYears = taxRule.logbookValidityYears;

    final previewVehicle = _buildPreviewVehicle();
    final isUte = _selectedVehicle.vehicleType == VehicleType.ute;
    final isCar =
        VehicleClassificationEngine.isCarForTaxPurposes(previewVehicle);
    final allowedMethods =
        VehicleClassificationEngine.allowedTaxMethods(previewVehicle);
    if (!allowedMethods.contains(_selectedTaxMethod)) {
      _selectedTaxMethod = isCar ? TaxMethod.logbook : allowedMethods.first;
      _autoCompareBoth = isCar;
      _hasChosenTaxMethod = true;
    }
    final visibleMethods = isCar
        ? [TaxMethod.logbook, TaxMethod.centsPerKm]
        : [TaxMethod.actualExpenses];

    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      centerWhenFits: false,
      appBar: AppBar(
        backgroundColor: AppColor.canvas,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              size: 18, color: AppColor.ink),
          onPressed: () =>
              setState(() => _stage = VehicleSetupStage.confirmVehicle),
        ),
      ),
      bottomAction: TactilePrimaryButton(
        label: widget.includeBluetoothSetup
            ? 'Continue to Auto-Track'
            : 'Save vehicle',
        trailingIcon: LucideIcons.arrowRight,
        onPressed: !_hasChosenTaxMethod
            ? null
            : () {
                HapticFeedback.mediumImpact();
                if (!widget.includeBluetoothSetup) {
                  _finishVehicleCreation();
                  return;
                }
                setState(() => _stage = VehicleSetupStage.bluetoothLink);
                _startBluetoothScan();
              },
      ),
      bodyBuilder: (context, budget) {
        final headerGap = budget.isCompact ? S.xs : S.xs;
        final sectionGap = budget.isCompact ? S.sm : S.md;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            S.xl,
            0,
            S.xl,
            S.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DisplayTextClamp(
                child: Text(
                  isCar
                      ? 'Maximise your ATO claim'
                      : 'Your vehicle uses actual costs',
                  style: AppType.title.copyWith(
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              SizedBox(height: headerGap),
              Text(
                isCar
                    ? 'We track both ATO methods and compare them at tax time.'
                    : _nonCarSubtitle(isUte),
                style: AppType.secondary.copyWith(color: AppColor.inkMuted),
              ),
              SizedBox(height: sectionGap),
              for (var i = 0; i < visibleMethods.length; i++) ...[
                if (i > 0) const SizedBox(height: S.sm),
                TaxOptionCard(
                  method: visibleMethods[i],
                  titleOverride: switch (visibleMethods[i]) {
                    TaxMethod.logbook when isCar => 'Logbook method',
                    TaxMethod.centsPerKm => 'Cents per kilometre',
                    TaxMethod.actualExpenses => 'Actual costs method',
                    _ => null,
                  },
                  badgeOverride: switch (visibleMethods[i]) {
                    TaxMethod.logbook when isCar => 'Recommended',
                    TaxMethod.actualExpenses => 'No car limit',
                    _ => null,
                  },
                  metricLabel: switch (visibleMethods[i]) {
                    TaxMethod.logbook when isCar =>
                      'No claim cap · Valid $logbookYears years',
                    TaxMethod.centsPerKm =>
                      'Capped at \$$maxClaimText/yr · ${rateCents}c/km',
                    TaxMethod.actualExpenses =>
                      'No claim cap · Actual running costs',
                    _ => null,
                  },
                  subtitleOverride: switch (visibleMethods[i]) {
                    TaxMethod.logbook when isCar =>
                      'Claim your business-use percentage of actual car costs (fuel, rego) with a $logbookWeeks-week logbook.',
                    TaxMethod.centsPerKm =>
                      'Claim a flat rate up to $maxKmText km/yr without expense receipts. Suits occasional driving.',
                    TaxMethod.actualExpenses =>
                      'Claim the business-use portion of actual running costs (fuel, rego, insurance, servicing, loan interest, depreciation). Keep receipts and trip records.',
                    _ => null,
                  },
                  isSelected: _hasChosenTaxMethod &&
                      _selectedTaxMethod == visibleMethods[i],
                  onSelect: () => setState(() {
                    _selectedTaxMethod = visibleMethods[i];
                    _autoCompareBoth =
                        isCar && visibleMethods[i] == TaxMethod.logbook;
                    _hasChosenTaxMethod = true;
                  }),
                ),
              ],
              if (isUte) ...[
                const SizedBox(height: S.sm),
                const Divider(height: 1, color: AppColor.hairline),
                const SizedBox(height: S.xs),
                Container(
                  decoration: BoxDecoration(
                    color: _isOverOneTonnePayload
                        ? AppColor.brandTint
                        : AppColor.surfaceMuted,
                    borderRadius: R.controlR,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.md,
                    vertical: S.xs,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Icon(
                        LucideIcons.truck,
                        size: 18,
                        color: _isOverOneTonnePayload
                            ? AppColor.brand
                            : AppColor.inkSubtle,
                      ),
                      const SizedBox(width: S.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '1 tonne or more payload?',
                              style: AppType.secondary.copyWith(
                                fontWeight: FontWeight.w600,
                                color: AppColor.ink,
                              ),
                            ),
                            Text(
                              'Payload 1t+ (not towing) uses actual costs only.',
                              style: AppType.secondary.copyWith(
                                color: AppColor.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: S.sm),
                      Switch.adaptive(
                        key: const Key('ute_one_tonne_payload_toggle'),
                        activeTrackColor: AppColor.brand,
                        value: _isOverOneTonnePayload,
                        onChanged: (value) {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _isOverOneTonnePayload = value;
                            _syncTaxMethodDefaultsForVehicle();
                          });
                        },
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: S.sm),
              Text(
                'You can change this anytime in Vehicle Settings.',
                textAlign: TextAlign.center,
                style: AppType.secondary.copyWith(color: AppColor.inkSubtle),
              ),
            ],
          ),
        );
      },
    );
  }

  String _nonCarSubtitle(bool isUte) {
    if (isUte && _isOverOneTonnePayload) {
      return 'Vehicles designed to carry 1 tonne or more are not classed as cars by the ATO, so car methods like Cents per kilometre do not apply.';
    }
    if (_selectedVehicle.vehicleType == VehicleType.truck) {
      return 'Trucks are not classed as cars by the ATO, so car methods like Cents per kilometre do not apply.';
    }
    return 'This vehicle is not classed as a car by the ATO, so car methods like Cents per kilometre do not apply.';
  }

  Widget _buildBluetoothLinkView() {
    if (_btScanSub == null && !_isBtScanning) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _stage == VehicleSetupStage.bluetoothLink &&
            _btScanSub == null) {
          _startBluetoothScan();
        }
      });
    }

    return AdaptiveActionPage(
      backgroundColor: AppColor.canvas,
      centerWhenFits: false,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              size: 18, color: AppColor.ink),
          onPressed: () {
            _btScanSub?.cancel();
            HardwareBluetoothService().stopScan();
            setState(() {
              _isBtScanning = false;
              _stage = VehicleSetupStage.taxMethod;
            });
          },
        ),
        title: Text(
          'Car Bluetooth',
          style: AppType.cardTitle.copyWith(fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
      ),
      bottomAction: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TactilePrimaryButton(
            label: 'Save car connection',
            onPressed: _finishVehicleCreation,
          ),
          const SizedBox(height: S.xs),
          Center(
            child: TextButton(
              onPressed: () {
                HapticFeedback.selectionClick();
                _selectedBluetoothDevice = null;
                _finishVehicleCreation();
              },
              child: Text(
                "I'm not in my car right now (Skip)",
                style: AppType.secondary.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColor.inkSubtle,
                ),
              ),
            ),
          ),
        ],
      ),
      bodyBuilder: (context, budget) => Padding(
        padding: EdgeInsets.fromLTRB(
          S.xl,
          budget.isCompact ? S.xs : S.sm,
          S.xl,
          S.xxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                color: AppColor.surface,
                borderRadius: R.cardR,
                border: Border.all(color: AppColor.line, width: 1.2),
                boxShadow: const [
                  BoxShadow(
                    color: AppColor.scrimSoft,
                    blurRadius: 14,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              padding: EdgeInsets.symmetric(
                vertical: budget.isCompact ? S.lg : S.xxl,
                horizontal: S.lg,
              ),
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: AppColor.surfaceSunken,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColor.line),
                        ),
                        child: Icon(
                          _selectedVehicle.vehicleType.iconData,
                          size: 28,
                          color: AppColor.ink,
                        ),
                      ),
                      Positioned(
                        bottom: -2,
                        right: -2,
                        child: Container(
                          padding: const EdgeInsets.all(S.xs),
                          decoration: BoxDecoration(
                            color: AppColor.ink,
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: AppColor.surface, width: 2),
                          ),
                          child: const Icon(
                            LucideIcons.bluetooth,
                            size: 11,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  DisplayTextClamp(
                    child: Text(
                      'Connect to ${_selectedVehicle.make} ${_selectedVehicle.model}',
                      textAlign: TextAlign.center,
                      style: AppType.titleSmall.copyWith(
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: S.sm),
                  Text(
                    'Auto-detect work trips the moment you get in your car.',
                    textAlign: TextAlign.center,
                    style: AppType.secondary.copyWith(
                      color: AppColor.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: budget.isCompact ? S.lg : S.xxl),
            if (_discoveredDevices.isNotEmpty) ...[
              AdaptiveRow(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'NEARBY BLUETOOTH DEVICES',
                    style: AppType.eyebrow.copyWith(
                      color: AppColor.inkSubtle,
                      letterSpacing: 0.5,
                    ),
                  ),
                  if (_isBtScanning)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColor.inkSubtle,
                      ),
                    )
                  else
                    TextButton.icon(
                      onPressed: _startBluetoothScan,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                        padding: const EdgeInsets.symmetric(
                          horizontal: S.sm,
                          vertical: S.xs,
                        ),
                      ),
                      icon: const Icon(
                        LucideIcons.refreshCw,
                        size: 14,
                        color: AppColor.inkSubtle,
                      ),
                      label: Text(
                        'Rescan',
                        style: AppType.eyebrow.copyWith(
                          color: AppColor.inkSubtle,
                          letterSpacing: 0,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: S.sm),
              Material(
                color: AppColor.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: R.cardR,
                  side: const BorderSide(color: AppColor.line),
                ),
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _discoveredDevices.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: AppColor.hairline),
                  itemBuilder: (ctx, idx) {
                    final dev = _discoveredDevices[idx];
                    final isSelected = _selectedBluetoothDevice == dev.name;
                    final isRecommended = HardwareBluetoothService()
                        .isRecommendedForVehicle(dev, _selectedVehicle.make);
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: S.lg, vertical: 6),
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColor.surfaceNavy
                              : isRecommended
                                  ? const Color(0xFFEFF6FF)
                                  : AppColor.surfaceSunken,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected
                                ? AppColor.surfaceNavy
                                : isRecommended
                                    ? const Color(0xFF93C5FD)
                                    : AppColor.line,
                          ),
                        ),
                        child: Icon(
                          dev.isAudioRoute
                              ? LucideIcons.speaker
                              : LucideIcons.bluetooth,
                          size: 18,
                          color: isSelected
                              ? Colors.white
                              : isRecommended
                                  ? const Color(0xFF2563EB)
                                  : AppColor.ink,
                        ),
                      ),
                      title: AdaptiveRow(
                        children: [
                          Expanded(
                            child: Text(
                              dev.name,
                              style: AppType.cardTitle.copyWith(
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                          if (isRecommended)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: S.xxs),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(6),
                                border:
                                    Border.all(color: const Color(0xFFBFDBFE)),
                              ),
                              child: Text(
                                'Matched',
                                style: AppType.eyebrow.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF2563EB),
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                        ],
                      ),
                      subtitle: Text(
                        dev.isAudioRoute
                            ? 'Active Car Audio / CarPlay'
                            : isRecommended
                                ? 'Recommended for ${_selectedVehicle.make}'
                                : 'Bluetooth Device',
                        style: AppType.secondary.copyWith(
                          color: isRecommended
                              ? const Color(0xFF2563EB)
                              : AppColor.inkSubtle,
                          fontWeight: isRecommended
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                      trailing: Icon(
                        isSelected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_off_rounded,
                        size: 20,
                        color: isSelected ? AppColor.brand : AppColor.line,
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _selectedBluetoothDevice = dev.name;
                        });
                      },
                    );
                  },
                ),
              ),
            ] else ...[
              Container(
                padding: const EdgeInsets.symmetric(
                    vertical: 28, horizontal: S.xl),
                decoration: BoxDecoration(
                  color: AppColor.surface,
                  borderRadius: R.cardR,
                  border: Border.all(color: AppColor.line),
                ),
                child: Column(
                  children: [
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColor.brand.withValues(alpha: 0.08),
                          ),
                        ),
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: AppColor.brand,
                          ),
                        ),
                        const Icon(
                          LucideIcons.bluetooth,
                          size: 16,
                          color: AppColor.brand,
                        ),
                      ],
                    ),
                    const SizedBox(height: S.lg),
                    Text(
                      'Listening for your car...',
                      textAlign: TextAlign.center,
                      style: AppType.cardTitle
                          .copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Turn on your car ignition or audio.\nDiscovered devices will appear automatically.',
                      textAlign: TextAlign.center,
                      style: AppType.secondary.copyWith(
                        color: AppColor.inkSubtle,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Extracted, performant Tax Option Card widget following Flutter element reuse best practices.

/// Formats numeric input with comma separators as thousands separators (e.g., 42150 -> 42,150)
class _ThousandsSeparatorInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) {
      return newValue.copyWith(text: '');
    }

    final cleanText = newValue.text.replaceAll(RegExp(r'[^\d]'), '');
    if (cleanText.isEmpty) {
      return newValue.copyWith(text: '');
    }

    final buffer = StringBuffer();
    final len = cleanText.length;
    for (int i = 0; i < len; i++) {
      if (i > 0 && (len - i) % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(cleanText[i]);
    }

    final formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

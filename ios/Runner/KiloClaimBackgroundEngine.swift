import Foundation
import CoreLocation
import CoreBluetooth
import CoreMotion
import AVFoundation
import UserNotifications

@objc class KiloClaimBackgroundEngine: NSObject, CBCentralManagerDelegate, CLLocationManagerDelegate {
    static let shared = KiloClaimBackgroundEngine()

    private enum PowerState {
        case deepSleep
        case armed
        case activeDriving
        case disconnectGrace
    }

    private var centralManager: CBCentralManager?
    private var locationManager: CLLocationManager?
    private var motionManager: CMMotionActivityManager?

    private let userDefaultsKeyTargetBT = "kiloclaim_native_target_bt_name"
    private let userDefaultsKeyTargetBTUuid = "kiloclaim_native_target_bt_uuid"
    private let userDefaultsKeyVehicleBTTargets = "kiloclaim_native_vehicle_bt_targets"
    private let userDefaultsKeyCompletedTrips = "kiloclaim_native_completed_trips"
    private let userDefaultsKeyInflightCheckpoint = "kiloclaim_inflight_trip_checkpoint"
    private let parkedRegionIdentifier = "KiloClaimParkedGeofence"

    static let tripReviewCategoryId = "KILOCLAIM_TRIP_REVIEW"
    static let markWorkActionId = "MARK_WORK_ACTION"
    static let markPersonalActionId = "MARK_PERSONAL_ACTION"

    private let parkedGeofenceRadiusMeters: CLLocationDistance = 200.0
    private let disconnectGraceSeconds: TimeInterval = 90.0
    private let stationaryAutoStopSeconds: TimeInterval = 240.0
    private let armedVerificationSeconds: TimeInterval = 45.0
    private let maxPlausibleSpeedMs: Double = 55.0 // ~198 km/h
    private let maxRouteWaypoints: Int = 120
    private let minWaypointSpacingMeters: CLLocationDistance = 30.0

    private var powerState: PowerState = .deepSleep
    private var isMotionMonitoringActive = false
    private var disconnectGraceWorkItem: DispatchWorkItem?
    private var armedTimeoutWorkItem: DispatchWorkItem?
    private var isAutomotiveConfirmed = false
    private var isTargetBluetoothConnected = false
    private var isCarPlayConnected = false
    private var isBluetoothHfpConnected = false
    private var tripTriggeredByBluetooth = false
    private var matchedVehicleId: String?
    private var tripConfidence: Double = 0.55
    private var tripDetectionSource: String = "motionAutomotiveOnly"
    private var consecutiveJumpRejections = 0

    private var startLocation: CLLocation?
    private var lastLocation: CLLocation?
    private var lastWaypointLocation: CLLocation?
    private var routeWaypoints: [(Double, Double)] = []
    private var parkedAnchorLocation: CLLocation?
    private var stationarySince: Date?
    private var accumulatedDistanceMeters: Double = 0.0
    private var tripStartTime: Date?
    private var activeTripId: String?
    private var lastCheckpointAt: Date?
    private var lastCheckpointDistanceMeters: Double = 0.0

    private override init() {
        super.init()
    }

    @objc func configure() {
        centralManager = CBCentralManager(
            delegate: self,
            queue: DispatchQueue.main,
            options: [
                CBCentralManagerOptionRestoreIdentifierKey: "KiloClaimCarBeacon",
                CBCentralManagerOptionShowPowerAlertKey: false
            ]
        )

        locationManager = CLLocationManager()
        locationManager?.delegate = self
        locationManager?.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager?.distanceFilter = 10.0
        locationManager?.activityType = .automotiveNavigation
        locationManager?.pausesLocationUpdatesAutomatically = true
        if #available(iOS 9.0, *) {
            locationManager?.allowsBackgroundLocationUpdates = true
        }
        if #available(iOS 11.0, *) {
            locationManager?.showsBackgroundLocationIndicator = true
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )

        if CMMotionActivityManager.isActivityAvailable() {
            let motionStatus = CMMotionActivityManager.authorizationStatus()
            if motionStatus == .authorized {
                startMotionMonitoring()
            } else {
                NSLog("[KiloClaimEngine] Motion activity not yet authorized (status: %d); deferring motion updates until permission flow.", motionStatus.rawValue)
            }
        }

        // Low-power SLC wake-up ensures iOS relaunches this engine even after termination.
        armPassiveDetectionIfAuthorized()
        registerNotificationCategories()
        recoverOrphanedCheckpointIfNeeded()

        checkActiveAudioRoute()
    }

    @objc func requestAlwaysAuthorization() {
        DispatchQueue.main.async {
            if self.locationManager == nil {
                self.configure()
            }
            let status = self.currentLocationAuthorizationStatus()
            if status == .authorizedAlways {
                self.armPassiveDetectionIfAuthorized()
            } else {
                self.locationManager?.requestAlwaysAuthorization()
            }
        }
    }

    @objc func startMotionMonitoring() {
        DispatchQueue.main.async {
            guard !self.isMotionMonitoringActive else { return }
            guard CMMotionActivityManager.isActivityAvailable() else { return }
            let motionStatus = CMMotionActivityManager.authorizationStatus()
            guard motionStatus == .authorized || motionStatus == .notDetermined else {
                NSLog("[KiloClaimEngine] Motion activity authorization denied or restricted (status: %d); skipping motion updates.", motionStatus.rawValue)
                return
            }
            let manager = self.motionManager ?? CMMotionActivityManager()
            self.motionManager = manager
            self.isMotionMonitoringActive = true
            let motionQueue = OperationQueue()
            motionQueue.qualityOfService = .utility
            manager.startActivityUpdates(to: motionQueue) { [weak self] activity in
                guard let self = self, let activity = activity else { return }
                DispatchQueue.main.async {
                    self.handleMotionActivity(activity)
                }
            }
        }
    }

    @objc func armPassiveDetectionIfAuthorized() {
        DispatchQueue.main.async {
            if self.locationManager == nil {
                self.configure()
                return
            }
            let locStatus = self.currentLocationAuthorizationStatus()
            if locStatus == .authorizedAlways {
                self.locationManager?.startMonitoringSignificantLocationChanges()
                self.locationManager?.startMonitoringVisits()
                if self.powerState == .deepSleep, let knownLocation = self.locationManager?.location {
                    self.plantParkedGeofence(at: knownLocation)
                }
                if CMMotionActivityManager.isActivityAvailable() &&
                    CMMotionActivityManager.authorizationStatus() == .authorized {
                    self.startMotionMonitoring()
                }
            } else {
                self.locationManager?.stopMonitoringVisits()
                NSLog("[KiloClaimEngine] Location authorization is not .authorizedAlways (status: %d); deferring SLC, visits, and geofence.", locStatus.rawValue)
            }
        }
    }

    private func currentLocationAuthorizationStatus() -> CLAuthorizationStatus {
        if #available(iOS 14.0, *) {
            return locationManager?.authorizationStatus ?? .notDetermined
        } else {
            return CLLocationManager.authorizationStatus()
        }
    }

    @objc func setTargetBluetoothTarget(name: String?, uuid: String?) {
        let defaults = UserDefaults.standard
        if let name = name, !name.isEmpty {
            defaults.set(name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines), forKey: userDefaultsKeyTargetBT)
        } else {
            defaults.removeObject(forKey: userDefaultsKeyTargetBT)
        }
        if let uuid = uuid, !uuid.isEmpty {
            defaults.set(uuid.lowercased().trimmingCharacters(in: .whitespacesAndNewlines), forKey: userDefaultsKeyTargetBTUuid)
        } else {
            defaults.removeObject(forKey: userDefaultsKeyTargetBTUuid)
        }
        checkActiveAudioRoute()
    }

    @objc func setTargetBluetoothName(_ name: String?) {
        setTargetBluetoothTarget(name: name, uuid: nil)
    }

    /// Multi-vehicle Bluetooth binding map: [{"vehicleId": "...", "name": "...", "uuid": "..."}]
    @objc func setVehicleBluetoothTargets(_ targets: [[String: Any]]) {
        let sanitized: [[String: String]] = targets.compactMap { item in
            let vehicleId = (item["vehicleId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = (item["name"] as? String)?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let uuid = (item["uuid"] as? String)?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !vehicleId.isEmpty && (!name.isEmpty || !uuid.isEmpty) else { return nil }
            return ["vehicleId": vehicleId, "name": name, "uuid": uuid]
        }
        UserDefaults.standard.set(sanitized, forKey: userDefaultsKeyVehicleBTTargets)
        checkActiveAudioRoute()
    }

    @objc func isCarAudioConnectedNow() -> Bool {
        checkActiveAudioRoute()
        return isCarPlayConnected || isTargetBluetoothConnected || isBluetoothHfpConnected
    }

    private func allConfiguredBluetoothTargets() -> [[String: String]] {
        let defaults = UserDefaults.standard
        if let multi = defaults.array(forKey: userDefaultsKeyVehicleBTTargets) as? [[String: String]], !multi.isEmpty {
            return multi
        }
        let name = defaults.string(forKey: userDefaultsKeyTargetBT) ?? ""
        let uuid = defaults.string(forKey: userDefaultsKeyTargetBTUuid) ?? ""
        if !name.isEmpty || !uuid.isEmpty {
            return [["vehicleId": "", "name": name, "uuid": uuid]]
        }
        return []
    }

    private var hasConfiguredBluetoothTargets: Bool {
        !allConfiguredBluetoothTargets().isEmpty
    }

    private var isMatchedVehicleAudioConnected: Bool {
        if hasConfiguredBluetoothTargets {
            return isTargetBluetoothConnected
        }
        return isCarPlayConnected
    }

    private func resolveVehicleIdForPortName(_ portNameLower: String) -> String? {
        for target in allConfiguredBluetoothTargets() {
            let name = target["name"] ?? ""
            if !name.isEmpty && (portNameLower == name || portNameLower.contains(name)) {
                return target["vehicleId"]
            }
        }
        return nil
    }

    @objc func getCompletedNativeTrips() -> [[String: Any]] {
        let defaults = UserDefaults.standard
        return defaults.array(forKey: userDefaultsKeyCompletedTrips) as? [[String: Any]] ?? []
    }

    @objc func acknowledgeNativeTripsIngested(_ tripIds: [String]) {
        let defaults = UserDefaults.standard
        guard var trips = defaults.array(forKey: userDefaultsKeyCompletedTrips) as? [[String: Any]] else { return }
        trips.removeAll { item in
            guard let id = item["id"] as? String else { return false }
            return tripIds.contains(id)
        }
        defaults.set(trips, forKey: userDefaultsKeyCompletedTrips)
    }

    @objc func classifyNativeTrip(tripId: String, classification: String) {
        let work = {
            let defaults = UserDefaults.standard
            guard var trips = defaults.array(forKey: self.userDefaultsKeyCompletedTrips) as? [[String: Any]] else { return }
            var updated = false
            for idx in trips.indices {
                if let id = trips[idx]["id"] as? String, id == tripId {
                    trips[idx]["classification"] = classification
                    trips[idx]["requiresReview"] = false
                    updated = true
                    break
                }
            }
            if updated {
                defaults.set(trips, forKey: self.userDefaultsKeyCompletedTrips)
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.sync(execute: work)
        }
    }

    @objc func getWatchdogTelemetry() -> [String: Any] {
        let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        var isPreciseLocation = true
        if #available(iOS 14.0, *) {
            isPreciseLocation = (locationManager?.accuracyAuthorization ?? .fullAccuracy) == .fullAccuracy
        }
        let isMotionAuthorized = CMMotionActivityManager.authorizationStatus() == .authorized
        return [
            "isLowPowerModeActive": isLowPower,
            "isPreciseLocationEnabled": isPreciseLocation,
            "isMotionAuthorized": isMotionAuthorized
        ]
    }

    // MARK: - CoreMotion Dual-Trigger Gate

    private func handleMotionActivity(_ activity: CMMotionActivity) {
        if activity.automotive && activity.confidence != .low {
            isAutomotiveConfirmed = true
            cancelDisconnectGraceTimer()
            updateTripFusionConfidence()

            if powerState == .armed {
                NSLog("[KiloClaim Native] CoreMotion automotive confirmed after geofence exit. Starting drive.")
                startNativeRecording(triggeredByBluetooth: isMatchedVehicleAudioConnected, seedLocation: parkedAnchorLocation)
            }
        } else if activity.walking || activity.stationary {
            isAutomotiveConfirmed = false
            if powerState == .activeDriving && !isMatchedVehicleAudioConnected && activity.walking && activity.confidence == .high {
                scheduleDisconnectGraceTimer()
            }
        }
    }

    // MARK: - AVAudioSession Route Observer (Classic BT / CarPlay)

    @objc private func handleAudioRouteChange(_ notification: Notification) {
        DispatchQueue.main.async {
            self.checkActiveAudioRoute()
        }
    }

    private func checkActiveAudioRoute() {
        let route = AVAudioSession.sharedInstance().currentRoute
        let outputs = route.outputs

        isCarPlayConnected = outputs.contains { $0.portType == .carAudio }
        isBluetoothHfpConnected = outputs.contains { $0.portType == .bluetoothHFP }

        let targets = allConfiguredBluetoothTargets()
        var targetMatched = false
        var resolvedVehicleId: String?

        if !targets.isEmpty {
            let allPorts = outputs + route.inputs
            let bluetoothPortTypes: Set<AVAudioSession.Port> = [
                .bluetoothHFP,
                .bluetoothA2DP,
                .bluetoothLE,
                .carAudio
            ]

            for port in allPorts where bluetoothPortTypes.contains(port.portType) {
                let portNameLower = port.portName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                if let vid = resolveVehicleIdForPortName(portNameLower) {
                    targetMatched = true
                    if !vid.isEmpty {
                        resolvedVehicleId = vid
                    }
                    break
                }
            }
        }

        isTargetBluetoothConnected = targetMatched
        if let vid = resolvedVehicleId {
            matchedVehicleId = vid
        }
        updateTripFusionConfidence()

        let matchedVehicleAudio = isMatchedVehicleAudioConnected
        let hasVehicleRoute = matchedVehicleAudio || (!hasConfiguredBluetoothTargets && isBluetoothHfpConnected && isAutomotiveConfirmed)
        if hasVehicleRoute {
            cancelDisconnectGraceTimer()
            if powerState == .deepSleep {
                if isAutomotiveConfirmed {
                    NSLog("[KiloClaim Native] Vehicle audio route connected + automotive motion confirmed. Starting autonomous trip.")
                    startNativeRecording(triggeredByBluetooth: matchedVehicleAudio, seedLocation: parkedAnchorLocation)
                } else {
                    NSLog("[KiloClaim Native] Vehicle audio route connected (CarPlay=\(isCarPlayConnected), HFP=\(isBluetoothHfpConnected), targetBT=\(targetMatched)). Arming until driving speed/motion is confirmed.")
                    armPassiveDetectionIfAuthorized()
                }
            } else if powerState == .armed && isAutomotiveConfirmed {
                NSLog("[KiloClaim Native] Armed + vehicle audio route + automotive motion confirmed. Starting autonomous trip.")
                startNativeRecording(triggeredByBluetooth: matchedVehicleAudio, seedLocation: parkedAnchorLocation)
            } else if powerState == .disconnectGrace {
                powerState = .activeDriving
                tripTriggeredByBluetooth = tripTriggeredByBluetooth || matchedVehicleAudio
            }
        } else if powerState == .activeDriving && tripTriggeredByBluetooth {
            scheduleDisconnectGraceTimer()
        }
    }

    private func evaluateSensorFusion() -> (confidence: Double, detectionSource: String) {
        let targetsConfigured = hasConfiguredBluetoothTargets
        if isCarPlayConnected && (!targetsConfigured || isTargetBluetoothConnected) {
            return (0.95, "carPlayAudioRoute")
        }
        if isTargetBluetoothConnected {
            return (0.92, "bluetoothCarAudio")
        }
        if !targetsConfigured && isBluetoothHfpConnected && isAutomotiveConfirmed {
            return (0.85, "bluetoothHfpWithMotion")
        }
        return (0.55, "motionAutomotiveOnly")
    }

    private func updateTripFusionConfidence() {
        guard powerState == .activeDriving || powerState == .disconnectGrace else { return }
        let fusion = evaluateSensorFusion()
        if fusion.confidence >= tripConfidence {
            tripConfidence = fusion.confidence
            tripDetectionSource = fusion.detectionSource
        }
    }

    // MARK: - Disconnect & Stationary Grace Timer

    private func scheduleDisconnectGraceTimer() {
        guard powerState == .activeDriving || powerState == .disconnectGrace else { return }
        powerState = .disconnectGrace
        if disconnectGraceWorkItem != nil { return }

        NSLog("[KiloClaim Native] Vehicle stop/disconnect detected. Starting 90-second grace window.")
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.disconnectGraceWorkItem = nil
            if self.powerState == .disconnectGrace && !self.isAutomotiveConfirmed && !self.isMatchedVehicleAudioConnected {
                NSLog("[KiloClaim Native] 90-second grace elapsed. Finalizing native trip.")
                self.finalizeNativeTrip()
            } else if self.powerState == .disconnectGrace {
                NSLog("[KiloClaim Native] 90-second grace elapsed but vehicle signal still active. Returning to activeDriving.")
                self.powerState = .activeDriving
            }
        }
        disconnectGraceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + disconnectGraceSeconds, execute: workItem)
    }

    private func cancelDisconnectGraceTimer() {
        disconnectGraceWorkItem?.cancel()
        disconnectGraceWorkItem = nil
    }

    // MARK: - Parked Geofence (GPS = 0% while parked)

    private func plantParkedGeofence(at location: CLLocation) {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        clearParkedGeofence()

        parkedAnchorLocation = location
        let region = CLCircularRegion(
            center: location.coordinate,
            radius: parkedGeofenceRadiusMeters,
            identifier: parkedRegionIdentifier
        )
        region.notifyOnExit = true
        region.notifyOnEntry = false
        locationManager?.startMonitoring(for: region)
    }

    private func clearParkedGeofence() {
        guard let regions = locationManager?.monitoredRegions else { return }
        for region in regions where region.identifier == parkedRegionIdentifier {
            locationManager?.stopMonitoring(for: region)
        }
    }

    // MARK: - CBCentralManagerDelegate (Passive System Inspection Only — No Continuous BLE Scan)

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            inspectConnectedBlePeripherals()
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String : Any]) {
        NSLog("[KiloClaim Native] Restored by iOS CoreBluetooth from background state.")
        inspectConnectedBlePeripherals()
    }

    private func resolveVehicleId(for peripheral: CBPeripheral) -> String? {
        let targets = allConfiguredBluetoothTargets()
        if targets.isEmpty { return nil }

        let peripheralUuid = peripheral.identifier.uuidString.lowercased()
        let peripheralName = peripheral.name?.lowercased() ?? ""

        for target in targets {
            let targetUuid = target["uuid"] ?? ""
            let targetName = target["name"] ?? ""
            if !targetUuid.isEmpty && peripheralUuid == targetUuid {
                return target["vehicleId"] ?? ""
            }
            if !targetName.isEmpty {
                if peripheralUuid == targetName || peripheralUuid.contains(targetName) {
                    return target["vehicleId"] ?? ""
                }
                if !peripheralName.isEmpty && (peripheralName == targetName || peripheralName.contains(targetName)) {
                    return target["vehicleId"] ?? ""
                }
            }
        }
        return nil
    }

    private func matchesTarget(peripheral: CBPeripheral) -> Bool {
        if let vid = resolveVehicleId(for: peripheral) {
            if !vid.isEmpty {
                matchedVehicleId = vid
            }
            return true
        }
        return false
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        if matchesTarget(peripheral: peripheral) {
            DispatchQueue.main.async {
                self.isTargetBluetoothConnected = true
                self.cancelDisconnectGraceTimer()
                if self.powerState == .disconnectGrace {
                    self.powerState = .activeDriving
                    self.tripTriggeredByBluetooth = true
                    self.updateTripFusionConfidence()
                } else if self.powerState == .activeDriving {
                    self.tripTriggeredByBluetooth = true
                    self.updateTripFusionConfidence()
                } else {
                    self.startNativeRecording(triggeredByBluetooth: true, seedLocation: self.parkedAnchorLocation)
                }
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if matchesTarget(peripheral: peripheral) {
            DispatchQueue.main.async {
                self.isTargetBluetoothConnected = false
                if self.powerState == .activeDriving {
                    self.scheduleDisconnectGraceTimer()
                }
            }
        }
    }

    private func inspectConnectedBlePeripherals() {
        guard !allConfiguredBluetoothTargets().isEmpty else { return }

        // Only query already-connected system peripherals; never run an unbounded BLE scan in background.
        if let connected = centralManager?.retrieveConnectedPeripherals(withServices: [
            CBUUID(string: "1800"),
            CBUUID(string: "1801"),
            CBUUID(string: "180A"),
        ]) {
            for peripheral in connected where matchesTarget(peripheral: peripheral) {
                DispatchQueue.main.async {
                    self.isTargetBluetoothConnected = true
                    self.cancelDisconnectGraceTimer()
                    if self.powerState == .deepSleep || self.powerState == .armed {
                        self.startNativeRecording(triggeredByBluetooth: true, seedLocation: self.parkedAnchorLocation)
                    } else if self.powerState == .activeDriving || self.powerState == .disconnectGrace {
                        self.tripTriggeredByBluetooth = true
                        self.updateTripFusionConfidence()
                    }
                }
                return
            }
        }
    }

    // MARK: - CLLocationManagerDelegate

    @available(iOS 14.0, *)
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        handleLocationAuthorizationChange(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        handleLocationAuthorizationChange(status)
    }

    private func handleLocationAuthorizationChange(_ status: CLAuthorizationStatus) {
        if status == .authorizedAlways {
            NSLog("[KiloClaimEngine] Location authorization escalated to .authorizedAlways; arming SLC and parked geofence immediately.")
            armPassiveDetectionIfAuthorized()
        }
    }

    @objc func startNativeRecording() {
        startNativeRecording(triggeredByBluetooth: isMatchedVehicleAudioConnected, seedLocation: parkedAnchorLocation)
    }

    private func startNativeRecording(triggeredByBluetooth: Bool, seedLocation: CLLocation?) {
        guard powerState != .activeDriving else { return }
        cancelArmedTimeout()
        powerState = .activeDriving
        tripTriggeredByBluetooth = triggeredByBluetooth
        let validSeed: CLLocation?
        if let seed = seedLocation, Date().timeIntervalSince(seed.timestamp) <= 900.0 {
            validSeed = seed
        } else {
            validSeed = nil
        }
        startLocation = validSeed
        lastLocation = validSeed
        lastWaypointLocation = validSeed
        routeWaypoints = []
        if let seed = validSeed {
            routeWaypoints.append((seed.coordinate.latitude, seed.coordinate.longitude))
        }
        stationarySince = nil
        consecutiveJumpRejections = 0
        accumulatedDistanceMeters = 0.0
        tripStartTime = Date()
        activeTripId = "native_\(Int(Date().timeIntervalSince1970 * 1000))"
        lastCheckpointAt = nil
        lastCheckpointDistanceMeters = 0.0
        let initialFusion = evaluateSensorFusion()
        tripConfidence = initialFusion.confidence
        tripDetectionSource = initialFusion.detectionSource

        DispatchQueue.main.async {
            self.clearParkedGeofence()
            self.locationManager?.pausesLocationUpdatesAutomatically = false
            self.locationManager?.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            self.locationManager?.startUpdatingLocation()
        }
    }

    @objc func finalizeNativeTrip() {
        guard powerState == .activeDriving || powerState == .disconnectGrace else { return }
        cancelDisconnectGraceTimer()
        cancelArmedTimeout()
        let finalAnchor = lastLocation ?? locationManager?.location
        let btMatched = tripTriggeredByBluetooth || isMatchedVehicleAudioConnected
        let finalConfidence = tripConfidence
        let finalDetectionSource = tripDetectionSource
        let finalVehicleId = matchedVehicleId
        let tripId = activeTripId ?? "native_\(Int(Date().timeIntervalSince1970 * 1000))"
        if let endLoc = lastLocation {
            appendRouteWaypoint(endLoc, force: true)
        }
        let encodedPolyline = encodePolyline(routeWaypoints)

        let distanceKm = accumulatedDistanceMeters / 1000.0
        let startedAtMs = (tripStartTime ?? Date()).timeIntervalSince1970 * 1000
        let startLat = startLocation?.coordinate.latitude ?? 0.0
        let startLng = startLocation?.coordinate.longitude ?? 0.0
        let endLat = lastLocation?.coordinate.latitude ?? 0.0
        let endLng = lastLocation?.coordinate.longitude ?? 0.0

        resetActiveTripState()

        DispatchQueue.main.async {
            self.locationManager?.stopUpdatingLocation()
            self.locationManager?.pausesLocationUpdatesAutomatically = true
            if let anchor = finalAnchor {
                self.plantParkedGeofence(at: anchor)
            }
        }

        guard distanceKm >= 0.1 else { return }

        var completedTrip: [String: Any] = [
            "id": tripId,
            "distanceKm": Double(round(100 * distanceKm) / 100),
            "startedAt": startedAtMs,
            "completedAt": Date().timeIntervalSince1970 * 1000,
            "startLatitude": startLat,
            "startLongitude": startLng,
            "endLatitude": endLat,
            "endLongitude": endLng,
            "source": btMatched ? "native_bluetooth_auto" : "native_motion_geofence",
            "vehicleBluetoothMatched": btMatched,
            "confidence": finalConfidence,
            "detectionSource": finalDetectionSource
        ]
        if let encoded = encodedPolyline, !encoded.isEmpty {
            completedTrip["routePolyline"] = encoded
        }
        if let vid = finalVehicleId, !vid.isEmpty {
            completedTrip["matchedVehicleId"] = vid
        }

        var existing = UserDefaults.standard.array(forKey: userDefaultsKeyCompletedTrips) as? [[String: Any]] ?? []
        existing.append(completedTrip)
        UserDefaults.standard.set(existing, forKey: userDefaultsKeyCompletedTrips)

        sendTripNotification(distanceKm: distanceKm, tripId: tripId)
    }

    private func resetActiveTripState() {
        powerState = .deepSleep
        stationarySince = nil
        consecutiveJumpRejections = 0
        tripTriggeredByBluetooth = false
        matchedVehicleId = nil
        routeWaypoints = []
        lastWaypointLocation = nil
        startLocation = nil
        lastLocation = nil
        accumulatedDistanceMeters = 0.0
        tripStartTime = nil
        activeTripId = nil
        lastCheckpointAt = nil
        lastCheckpointDistanceMeters = 0.0
        tripConfidence = 0.55
        tripDetectionSource = "motionAutomotiveOnly"
        clearInflightCheckpoint()
    }

    private func scheduleArmedTimeout() {
        cancelArmedTimeout()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.armedTimeoutWorkItem = nil
            guard self.powerState == .armed else { return }
            NSLog("[KiloClaim Native] 45s armed window expired without automotive motion. Returning to deepSleep.")
            self.powerState = .deepSleep
            self.locationManager?.stopUpdatingLocation()
            self.locationManager?.pausesLocationUpdatesAutomatically = true
            if let anchor = self.locationManager?.location ?? self.parkedAnchorLocation {
                self.plantParkedGeofence(at: anchor)
            }
        }
        armedTimeoutWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + armedVerificationSeconds, execute: workItem)
    }

    private func cancelArmedTimeout() {
        armedTimeoutWorkItem?.cancel()
        armedTimeoutWorkItem = nil
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard region.identifier == parkedRegionIdentifier else { return }
        guard powerState == .deepSleep else { return }

        powerState = .armed
        NSLog("[KiloClaim Native] Exited 200m parked geofence. Armed for CoreMotion/speed confirmation.")
        if isAutomotiveConfirmed || isMatchedVehicleAudioConnected {
            startNativeRecording(triggeredByBluetooth: isMatchedVehicleAudioConnected, seedLocation: parkedAnchorLocation)
        } else {
            DispatchQueue.main.async {
                self.locationManager?.desiredAccuracy = kCLLocationAccuracyHundredMeters
                self.locationManager?.startUpdatingLocation()
            }
            scheduleArmedTimeout()
        }
    }

    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        guard visit.departureDate != Date.distantFuture else { return }
        guard powerState == .deepSleep || powerState == .armed else { return }

        let visitLocation = CLLocation(latitude: visit.coordinate.latitude, longitude: visit.coordinate.longitude)
        NSLog("[KiloClaim Native] CLVisit departure detected; waking evaluation.")
        if isAutomotiveConfirmed || isMatchedVehicleAudioConnected {
            startNativeRecording(
                triggeredByBluetooth: isMatchedVehicleAudioConnected,
                seedLocation: parkedAnchorLocation ?? visitLocation
            )
        } else if powerState == .deepSleep {
            powerState = .armed
            DispatchQueue.main.async {
                self.locationManager?.desiredAccuracy = kCLLocationAccuracyBestForNavigation
                self.locationManager?.startUpdatingLocation()
            }
            scheduleArmedTimeout()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Core Location can deliver an entire segment after a background wake.
        for fix in locations {
            processLocationFix(fix)
        }
    }

    private func processLocationFix(_ latest: CLLocation) {
        guard CLLocationCoordinate2DIsValid(latest.coordinate),
              latest.timestamp.timeIntervalSinceNow <= 5 else { return }
        if let previous = lastLocation, latest.timestamp <= previous.timestamp { return }
        if lastLocation == nil, let start = tripStartTime,
           latest.timestamp.timeIntervalSince(start) < -30 { return }
        if (powerState == .deepSleep || powerState == .armed),
           latest.timestamp.timeIntervalSinceNow < -60 { return }
        guard latest.horizontalAccuracy >= 0 && latest.horizontalAccuracy <= 65.0 else { return }

        // SLC or armed wake-up while sleeping: promote if moving at vehicle speed (> 18 km/h = 5.0 m/s) or automotive.
        if powerState == .deepSleep || powerState == .armed {
            var effectiveSpeed = latest.speed
            if effectiveSpeed < 0, let anchor = parkedAnchorLocation {
                let dt = max(1.0, latest.timestamp.timeIntervalSince(anchor.timestamp))
                effectiveSpeed = latest.distance(from: anchor) / dt
            }
            if effectiveSpeed >= 5.0 || (isAutomotiveConfirmed && effectiveSpeed >= 2.5) {
                startNativeRecording(
                    triggeredByBluetooth: isMatchedVehicleAudioConnected,
                    seedLocation: parkedAnchorLocation ?? latest
                )
            } else if powerState == .deepSleep && parkedAnchorLocation == nil {
                plantParkedGeofence(at: latest)
            }
            return
        }

        guard powerState == .activeDriving || powerState == .disconnectGrace else { return }

        if startLocation == nil {
            startLocation = latest
            lastLocation = latest
            appendRouteWaypoint(latest, force: true)
            persistInflightCheckpointIfNeeded()
            return
        }

        if let prev = lastLocation {
            let delta = latest.distance(from: prev)
            let dt = latest.timestamp.timeIntervalSince(prev.timestamp)
            let impliedSpeed = delta / dt

            if accumulatedDistanceMeters == 0.0 && impliedSpeed > maxPlausibleSpeedMs {
                // Initial seed/anchor was stale; re-anchor to live GPS instead of dropping updates.
                startLocation = latest
                lastLocation = latest
                routeWaypoints = []
                lastWaypointLocation = nil
                appendRouteWaypoint(latest, force: true)
                stationarySince = nil
                consecutiveJumpRejections = 0
            } else if delta > 3.0 && impliedSpeed <= maxPlausibleSpeedMs {
                accumulatedDistanceMeters += delta
                lastLocation = latest
                appendRouteWaypoint(latest, force: false)
                stationarySince = nil
                consecutiveJumpRejections = 0
                if powerState == .disconnectGrace && latest.speed >= 4.0 {
                    cancelDisconnectGraceTimer()
                    powerState = .activeDriving
                }
            } else if delta > 3.0 && impliedSpeed > maxPlausibleSpeedMs {
                consecutiveJumpRejections += 1
                if consecutiveJumpRejections >= 2 {
                    lastLocation = latest
                    consecutiveJumpRejections = 0
                }
            } else if latest.speed >= 0 && latest.speed < 0.8 && !isMatchedVehicleAudioConnected {
                // No-Bluetooth fallback: finalize after 4 minutes stationary.
                let now = Date()
                if stationarySince == nil {
                    stationarySince = now
                } else if let since = stationarySince, now.timeIntervalSince(since) >= stationaryAutoStopSeconds {
                    finalizeNativeTrip()
                }
            }
        } else {
            lastLocation = latest
            if startLocation == nil {
                startLocation = latest
            }
        }

        if powerState == .activeDriving || powerState == .disconnectGrace {
            persistInflightCheckpointIfNeeded()
        }
    }

    // MARK: - Mid-Drive Crash/Jetsam Checkpointing

    private func persistInflightCheckpointIfNeeded() {
        let now = Date()
        let timeDelta = lastCheckpointAt.map { now.timeIntervalSince($0) } ?? Double.greatestFiniteMagnitude
        let distanceDelta = accumulatedDistanceMeters - lastCheckpointDistanceMeters

        guard lastCheckpointAt == nil || timeDelta >= 30.0 || distanceDelta >= 500.0 else {
            return
        }

        let tripId = activeTripId ?? "native_\(Int((tripStartTime ?? now).timeIntervalSince1970 * 1000))"
        activeTripId = tripId
        lastCheckpointAt = now
        lastCheckpointDistanceMeters = accumulatedDistanceMeters

        let waypointPairs: [[Double]] = routeWaypoints.map { [$0.0, $0.1] }
        let checkpoint: [String: Any] = [
            "tripId": tripId,
            "startedAtMs": (tripStartTime ?? now).timeIntervalSince1970 * 1000,
            "startLat": startLocation?.coordinate.latitude ?? 0.0,
            "startLng": startLocation?.coordinate.longitude ?? 0.0,
            "lastLat": lastLocation?.coordinate.latitude ?? 0.0,
            "lastLng": lastLocation?.coordinate.longitude ?? 0.0,
            "lastUpdateMs": now.timeIntervalSince1970 * 1000,
            "accumulatedDistanceMeters": accumulatedDistanceMeters,
            "waypoints": waypointPairs,
            "vehicleBluetoothMatched": tripTriggeredByBluetooth || isMatchedVehicleAudioConnected,
            "matchedVehicleId": matchedVehicleId ?? "",
            "confidence": tripConfidence,
            "detectionSource": tripDetectionSource,
            "isCarPlayConnected": isCarPlayConnected,
            "isBluetoothHfpConnected": isBluetoothHfpConnected
        ]
        UserDefaults.standard.set(checkpoint, forKey: userDefaultsKeyInflightCheckpoint)
    }

    private func clearInflightCheckpoint() {
        UserDefaults.standard.removeObject(forKey: userDefaultsKeyInflightCheckpoint)
    }

    private func recoverOrphanedCheckpointIfNeeded() {
        let defaults = UserDefaults.standard
        guard let checkpoint = defaults.dictionary(forKey: userDefaultsKeyInflightCheckpoint) else {
            return
        }
        defaults.removeObject(forKey: userDefaultsKeyInflightCheckpoint)

        let nowMs = Date().timeIntervalSince1970 * 1000
        guard let lastUpdateMs = checkpoint["lastUpdateMs"] as? Double, lastUpdateMs > 0 else {
            NSLog("[KiloClaim Native] Cleared corrupt inflight checkpoint (missing/invalid lastUpdateMs).")
            return
        }
        let ageMs = nowMs - lastUpdateMs
        let distanceMeters = (checkpoint["accumulatedDistanceMeters"] as? Double) ?? 0.0

        guard ageMs > 5.0 * 60.0 * 1000.0 && distanceMeters >= 150.0 else {
            NSLog("[KiloClaim Native] Cleared recent/short inflight checkpoint (ageMs=%.0f, distanceMeters=%.1f).", ageMs, distanceMeters)
            return
        }

        let tripId = (checkpoint["tripId"] as? String) ?? "native_\(Int(lastUpdateMs))"
        let startedAtMs = (checkpoint["startedAtMs"] as? Double) ?? lastUpdateMs
        let startLat = (checkpoint["startLat"] as? Double) ?? 0.0
        let startLng = (checkpoint["startLng"] as? Double) ?? 0.0
        let lastLat = (checkpoint["lastLat"] as? Double) ?? 0.0
        let lastLng = (checkpoint["lastLng"] as? Double) ?? 0.0
        let btMatched = (checkpoint["vehicleBluetoothMatched"] as? Bool) ?? false
        let confidence = (checkpoint["confidence"] as? Double) ?? 0.55
        let detectionSource = (checkpoint["detectionSource"] as? String) ?? "motionAutomotiveOnly"
        let rawWaypoints = checkpoint["waypoints"] as? [[Double]] ?? []
        let waypointTuples: [(Double, Double)] = rawWaypoints.compactMap { pair in
            guard pair.count >= 2 else { return nil }
            return (pair[0], pair[1])
        }
        let encodedPolyline = encodePolyline(waypointTuples)
        let distanceKm = distanceMeters / 1000.0

        var completedTrip: [String: Any] = [
            "id": tripId,
            "distanceKm": Double(round(100 * distanceKm) / 100),
            "startedAt": startedAtMs,
            "completedAt": lastUpdateMs,
            "startLatitude": startLat,
            "startLongitude": startLng,
            "endLatitude": lastLat,
            "endLongitude": lastLng,
            "source": btMatched ? "native_bluetooth_auto" : "native_motion_geofence",
            "vehicleBluetoothMatched": btMatched,
            "confidence": confidence,
            "detectionSource": detectionSource
        ]
        if let encoded = encodedPolyline, !encoded.isEmpty {
            completedTrip["routePolyline"] = encoded
        }
        if let vid = checkpoint["matchedVehicleId"] as? String, !vid.isEmpty {
            completedTrip["matchedVehicleId"] = vid
        }

        var existing = defaults.array(forKey: userDefaultsKeyCompletedTrips) as? [[String: Any]] ?? []
        let alreadyExists = existing.contains { ($0["id"] as? String) == tripId }
        if !alreadyExists {
            existing.append(completedTrip)
            defaults.set(existing, forKey: userDefaultsKeyCompletedTrips)
            NSLog("[KiloClaim Native] Recovered orphaned mid-drive checkpoint %@ (%.2f km).", tripId, distanceKm)
        }
    }

    private func registerNotificationCategories() {
        let workAction = UNNotificationAction(
            identifier: KiloClaimBackgroundEngine.markWorkActionId,
            title: "Mark as Work",
            options: []
        )
        let personalAction = UNNotificationAction(
            identifier: KiloClaimBackgroundEngine.markPersonalActionId,
            title: "Mark as Personal",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: KiloClaimBackgroundEngine.tripReviewCategoryId,
            actions: [workAction, personalAction],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    private func sendTripNotification(distanceKm: Double, tripId: String) {
        let content = UNMutableNotificationContent()
        content.title = "KiloClaim Auto-Log Complete"
        content.body = String(format: "Recorded %.1f km trip. Ready for 1-tap review.", distanceKm)
        content.sound = .default
        content.categoryIdentifier = KiloClaimBackgroundEngine.tripReviewCategoryId
        content.userInfo = ["tripId": tripId]

        let request = UNNotificationRequest(
            identifier: "kiloclaim_trip_\(Date().timeIntervalSince1970)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    // MARK: - Route Waypoint Sampling & Google Encoded Polyline

    private func appendRouteWaypoint(_ location: CLLocation, force: Bool) {
        if !force, let lastWp = lastWaypointLocation {
            if location.distance(from: lastWp) < minWaypointSpacingMeters {
                return
            }
        }
        let coord = (location.coordinate.latitude, location.coordinate.longitude)
        if routeWaypoints.count >= maxRouteWaypoints {
            // Downsample odd indices while keeping first and latest to bound memory O(1)
            var reduced: [(Double, Double)] = []
            for (idx, pt) in routeWaypoints.enumerated() where idx == 0 || idx % 2 == 0 {
                reduced.append(pt)
            }
            routeWaypoints = reduced
        }
        routeWaypoints.append(coord)
        lastWaypointLocation = location
    }

    private func encodePolyline(_ points: [(Double, Double)]) -> String? {
        let validPoints = points.filter {
            $0.0.isFinite && $0.1.isFinite && abs($0.0) <= 90.0 && abs($0.1) <= 180.0
        }
        guard validPoints.count >= 2 else { return nil }
        var result = ""
        var prevLat = 0
        var prevLng = 0

        for (lat, lng) in validPoints {
            let latE5 = Int((lat * 1e5).rounded())
            let lngE5 = Int((lng * 1e5).rounded())
            result.append(encodeSignedValue(latE5 - prevLat))
            result.append(encodeSignedValue(lngE5 - prevLng))
            prevLat = latE5
            prevLng = lngE5
        }
        return result
    }

    private func encodeSignedValue(_ value: Int) -> String {
        var v = value < 0 ? ~(value << 1) : (value << 1)
        var out = ""
        while v >= 0x20 {
            let code = (0x20 | (v & 0x1f)) + 63
            if let scalar = UnicodeScalar(code) {
                out.append(Character(scalar))
            }
            v >>= 5
        }
        if let scalar = UnicodeScalar(v + 63) {
            out.append(Character(scalar))
        }
        return out
    }
}

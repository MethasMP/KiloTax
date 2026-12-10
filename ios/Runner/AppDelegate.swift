import Flutter
import UIKit
import CoreLocation
import MapKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let channelName = "kiloclaim/hardware_telemetry"
  private var isTelemetryChannelRegistered = false
  private let geocoder = CLGeocoder()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    KiloClaimBackgroundEngine.shared.configure()
    if UNUserNotificationCenter.current().delegate == nil {
      UNUserNotificationCenter.current().delegate = self
    }

    if let controller = window?.rootViewController as? FlutterViewController {
      registerTelemetryChannel(binaryMessenger: controller.binaryMessenger)
      if let mapRegistrar = registrar(forPlugin: "NativeRouteMapPlugin") {
        mapRegistrar.register(NativeRouteMapViewFactory(), withId: "kiloclaim/native_map")
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerTelemetryChannel(binaryMessenger: engineBridge.applicationRegistrar.messenger())
    engineBridge.applicationRegistrar.register(
      NativeRouteMapViewFactory(),
      withId: "kiloclaim/native_map"
    )
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let userInfo = response.notification.request.content.userInfo
    if let tripId = userInfo["tripId"] as? String {
      if response.actionIdentifier == KiloClaimBackgroundEngine.markWorkActionId {
        KiloClaimBackgroundEngine.shared.classifyNativeTrip(tripId: tripId, classification: "business")
      } else if response.actionIdentifier == KiloClaimBackgroundEngine.markPersonalActionId {
        KiloClaimBackgroundEngine.shared.classifyNativeTrip(tripId: tripId, classification: "personal")
      }
    }
    completionHandler()
  }

  private func registerTelemetryChannel(binaryMessenger: FlutterBinaryMessenger) {
    guard !isTelemetryChannelRegistered else { return }
    isTelemetryChannelRegistered = true

    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: binaryMessenger)
    channel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) in
      switch call.method {
      case "setTargetBluetoothName":
        let name = call.arguments as? String
        KiloClaimBackgroundEngine.shared.setTargetBluetoothName(name)
        result(true)
      case "setTargetBluetoothTarget":
        let args = call.arguments as? [String: Any]
        let name = args?["name"] as? String
        let uuid = args?["uuid"] as? String
        KiloClaimBackgroundEngine.shared.setTargetBluetoothTarget(name: name, uuid: uuid)
        result(true)
      case "setVehicleBluetoothTargets":
        let targets = call.arguments as? [[String: Any]] ?? []
        KiloClaimBackgroundEngine.shared.setVehicleBluetoothTargets(targets)
        result(true)
      case "getCompletedNativeTrips":
        let trips = KiloClaimBackgroundEngine.shared.getCompletedNativeTrips()
        result(trips)
      case "acknowledgeNativeTripsIngested":
        let tripIds = call.arguments as? [String] ?? []
        KiloClaimBackgroundEngine.shared.acknowledgeNativeTripsIngested(tripIds)
        result(true)
      case "isCarAudioConnected":
        result(KiloClaimBackgroundEngine.shared.isCarAudioConnectedNow())
      case "requestAlwaysLocation":
        KiloClaimBackgroundEngine.shared.requestAlwaysAuthorization()
        result(true)
      case "startMotionMonitoring":
        KiloClaimBackgroundEngine.shared.startMotionMonitoring()
        result(true)
      case "armPassiveDriveDetection":
        KiloClaimBackgroundEngine.shared.armPassiveDetectionIfAuthorized()
        result(true)
      case "areNotificationsEnabled":
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          DispatchQueue.main.async {
            let enabled = settings.authorizationStatus == .authorized ||
              settings.authorizationStatus == .provisional
            result(enabled)
          }
        }
      case "requestNotificationPermission":
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
          DispatchQueue.main.async {
            result(granted)
          }
        }
      case "requestBatteryOptimizationExemption":
        result(true)
      case "isBatteryOptimizationExempt":
        result(true)
      case "getWatchdogTelemetry":
        result(KiloClaimBackgroundEngine.shared.getWatchdogTelemetry())
      case "reverseGeocode":
        guard let args = call.arguments as? [String: Any],
              let lat = args["lat"] as? Double,
              let lng = args["lng"] as? Double else {
          result(nil)
          return
        }
        let location = CLLocation(latitude: lat, longitude: lng)
        self.geocoder.reverseGeocodeLocation(location) { placemarks, _ in
          guard let pm = placemarks?.first else {
            result(nil)
            return
          }
          let street = [pm.subThoroughfare, pm.thoroughfare]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
          let suburb = pm.locality ?? pm.subLocality ?? ""
          let state = pm.administrativeArea ?? ""
          let parts = [street, [suburb, state].filter { !$0.isEmpty }.joined(separator: " ")]
            .filter { !$0.isEmpty }
          result(parts.isEmpty ? pm.name : parts.joined(separator: ", "))
        }
      case "calculateMapKitRoute":
        guard let args = call.arguments as? [String: Any],
              let startLat = (args["startLat"] as? NSNumber)?.doubleValue,
              let startLng = (args["startLng"] as? NSNumber)?.doubleValue,
              let endLat = (args["endLat"] as? NSNumber)?.doubleValue,
              let endLng = (args["endLng"] as? NSNumber)?.doubleValue,
              startLat.isFinite, startLng.isFinite,
              endLat.isFinite, endLng.isFinite,
              abs(startLat) <= 90, abs(startLng) <= 180,
              abs(endLat) <= 90, abs(endLng) <= 180 else {
          result(nil)
          return
        }
        let includeGeometry = (args["includeGeometry"] as? Bool) ?? true
        let startCoord = CLLocationCoordinate2D(latitude: startLat, longitude: startLng)
        let endCoord = CLLocationCoordinate2D(latitude: endLat, longitude: endLng)
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: startCoord))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: endCoord))
        request.transportType = .automobile
        request.requestsAlternateRoutes = false

        MKDirections(request: request).calculate { response, error in
          guard error == nil, let route = response?.routes.first else {
            result(nil)
            return
          }
          let polyline: String? = includeGeometry ? Self.encodePolyline(route.polyline) : nil
          result([
            "distanceMeters": route.distance,
            "durationSeconds": route.expectedTravelTime,
            "geometryPolyline": polyline as Any,
          ])
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func encodePolyline(_ polyline: MKPolyline) -> String? {
    let count = polyline.pointCount
    guard count > 0 else { return nil }
    let buffer = UnsafeBufferPointer(start: polyline.points(), count: count)
    var encoded = String()
    encoded.reserveCapacity(count * 4)
    var lastLat = 0
    var lastLng = 0
    var hasValidPoint = false

    for mapPoint in buffer {
      let coord = mapPoint.coordinate
      guard coord.latitude.isFinite, coord.longitude.isFinite,
            abs(coord.latitude) <= 90, abs(coord.longitude) <= 180 else {
        continue
      }
      hasValidPoint = true
      let lat = Int(round(coord.latitude * 1e5))
      let lng = Int(round(coord.longitude * 1e5))
      appendEncodedValue(lat - lastLat, to: &encoded)
      appendEncodedValue(lng - lastLng, to: &encoded)
      lastLat = lat
      lastLng = lng
    }

    return hasValidPoint ? encoded : nil
  }

  private static func appendEncodedValue(_ value: Int, to output: inout String) {
    var v = value < 0 ? ~(value << 1) : (value << 1)
    while v >= 0x20 {
      if let scalar = UnicodeScalar((0x20 | (v & 0x1F)) + 63) {
        output.append(Character(scalar))
      }
      v >>= 5
    }
    if let scalar = UnicodeScalar(v + 63) {
      output.append(Character(scalar))
    }
  }
}

// MARK: - Native Apple MapKit Route Platform View

final class NativeRouteMapViewFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativeRouteMapView(frame: frame, arguments: args)
  }
}

private final class RouteEndpointAnnotation: MKPointAnnotation {
  let isStart: Bool

  init(coordinate: CLLocationCoordinate2D, isStart: Bool) {
    self.isStart = isStart
    super.init()
    self.coordinate = coordinate
  }
}

private final class RouteCameraMKMapView: MKMapView {
  var pendingMapRect: MKMapRect?
  var pendingRegion: MKCoordinateRegion?
  var pendingEdgePadding: UIEdgeInsets = .zero
  private var lastFittedSize: CGSize = .zero

  override func layoutSubviews() {
    super.layoutSubviews()
    let size = bounds.size
    guard size.width > 0, size.height > 0, size != lastFittedSize else { return }
    lastFittedSize = size
    applyCamera()
  }

  func applyCamera() {
    if let rect = pendingMapRect, !rect.isNull {
      setVisibleMapRect(rect, edgePadding: pendingEdgePadding, animated: false)
    } else if let region = pendingRegion {
      setRegion(region, animated: false)
    }
  }
}

final class NativeRouteMapView: NSObject, FlutterPlatformView, MKMapViewDelegate {
  private static let brandColor = UIColor(red: 229.0 / 255.0, green: 72.0 / 255.0, blue: 21.0 / 255.0, alpha: 1.0)
  private static let startColor = UIColor(red: 22.0 / 255.0, green: 101.0 / 255.0, blue: 52.0 / 255.0, alpha: 1.0)
  private static let endpointReuseId = "kiloclaim_endpoint"

  private let mapView: RouteCameraMKMapView
  private let compact: Bool

  init(frame: CGRect, arguments args: Any?) {
    let params = args as? [String: Any] ?? [:]
    let compact = (params["compact"] as? Bool) ?? false
    self.compact = compact
    self.mapView = RouteCameraMKMapView(frame: frame)

    super.init()

    mapView.delegate = self
    mapView.mapType = .mutedStandard
    mapView.isUserInteractionEnabled = false
    mapView.isZoomEnabled = false
    mapView.isScrollEnabled = false
    mapView.isRotateEnabled = false
    mapView.isPitchEnabled = false
    mapView.showsCompass = false
    mapView.showsScale = false
    mapView.pointOfInterestFilter = compact ? .excludingAll : .includingAll

    let rawPoints = params["points"] as? [Any] ?? []
    var coords = rawPoints.compactMap { Self.parseCoordinate($0) }
    let startCoord = Self.parseCoordinate(params["start"])
    let endCoord = Self.parseCoordinate(params["end"])

    var boundingRect: MKMapRect?

    if coords.count >= 2 {
      let polyline = MKPolyline(coordinates: &coords, count: coords.count)
      mapView.addOverlay(polyline)
      boundingRect = polyline.boundingMapRect
    }

    let effectiveStart = coords.count >= 2 ? coords.first : startCoord
    let effectiveEnd = coords.count >= 2 ? coords.last : endCoord

    if let s = effectiveStart, !Self.coordinatesEqual(s, effectiveEnd) {
      mapView.addAnnotation(RouteEndpointAnnotation(coordinate: s, isStart: true))
    }
    if let e = effectiveEnd {
      mapView.addAnnotation(RouteEndpointAnnotation(coordinate: e, isStart: false))
    } else if let s = effectiveStart {
      mapView.addAnnotation(RouteEndpointAnnotation(coordinate: s, isStart: true))
    }

    if boundingRect == nil, let s = effectiveStart, let e = effectiveEnd, !Self.coordinatesEqual(s, e) {
      let p1 = MKMapPoint(s)
      let p2 = MKMapPoint(e)
      boundingRect = MKMapRect(
        x: min(p1.x, p2.x),
        y: min(p1.y, p2.y),
        width: abs(p1.x - p2.x),
        height: abs(p1.y - p2.y)
      )
    }

    let insets = compact
      ? UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
      : UIEdgeInsets(top: 32, left: 32, bottom: 32, right: 32)
    mapView.pendingEdgePadding = insets

    if let rect = boundingRect, !rect.isNull, rect.size.width > 0 || rect.size.height > 0 {
      // Ensure a minimum span (~400m) so very short trips still show surrounding streets.
      let minSpan = 2500.0
      let adjustedWidth = max(rect.size.width, minSpan)
      let adjustedHeight = max(rect.size.height, minSpan)
      let adjustedRect = MKMapRect(
        x: rect.midX - adjustedWidth / 2.0,
        y: rect.midY - adjustedHeight / 2.0,
        width: adjustedWidth,
        height: adjustedHeight
      )
      mapView.pendingMapRect = adjustedRect
    } else if let single = effectiveStart ?? effectiveEnd ?? coords.first {
      let meters: CLLocationDistance = compact ? 800 : 1200
      mapView.pendingRegion = MKCoordinateRegion(
        center: single,
        latitudinalMeters: meters,
        longitudinalMeters: meters
      )
    }

    mapView.applyCamera()
  }

  func view() -> UIView {
    return mapView
  }

  func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
    if let polyline = overlay as? MKPolyline {
      let renderer = MKPolylineRenderer(polyline: polyline)
      renderer.strokeColor = Self.brandColor
      renderer.lineWidth = compact ? 3.0 : 4.5
      renderer.lineCap = .round
      renderer.lineJoin = .round
      return renderer
    }
    return MKOverlayRenderer(overlay: overlay)
  }

  func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
    guard let endpoint = annotation as? RouteEndpointAnnotation else {
      return nil
    }
    let view = mapView.dequeueReusableAnnotationView(withIdentifier: Self.endpointReuseId)
      ?? MKAnnotationView(annotation: endpoint, reuseIdentifier: Self.endpointReuseId)
    view.annotation = endpoint
    view.canShowCallout = false

    let size: CGFloat = compact ? 10.0 : 14.0
    view.frame = CGRect(x: 0, y: 0, width: size, height: size)
    view.backgroundColor = endpoint.isStart ? Self.startColor : Self.brandColor
    view.layer.cornerRadius = size / 2.0
    view.layer.borderColor = UIColor.white.cgColor
    view.layer.borderWidth = 2.0
    view.layer.shadowColor = UIColor.black.cgColor
    view.layer.shadowOpacity = 0.22
    view.layer.shadowRadius = 2.0
    view.layer.shadowOffset = CGSize(width: 0, height: 1)
    return view
  }

  private static func parseCoordinate(_ raw: Any?) -> CLLocationCoordinate2D? {
    guard let pair = raw as? [Any], pair.count >= 2,
          let lat = (pair[0] as? NSNumber)?.doubleValue,
          let lng = (pair[1] as? NSNumber)?.doubleValue,
          lat.isFinite, lng.isFinite,
          abs(lat) <= 90, abs(lng) <= 180,
          !(lat == 0 && lng == 0) else {
      return nil
    }
    return CLLocationCoordinate2D(latitude: lat, longitude: lng)
  }

  private static func coordinatesEqual(
    _ a: CLLocationCoordinate2D,
    _ b: CLLocationCoordinate2D?
  ) -> Bool {
    guard let b = b else { return false }
    return abs(a.latitude - b.latitude) < 1e-6 && abs(a.longitude - b.longitude) < 1e-6
  }
}

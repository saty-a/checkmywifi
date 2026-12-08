import CoreLocation
import Flutter
import Network
import NetworkExtension
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let connectionReader = ConnectionReader()
  private var connectionChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.sun2.checkmywifi/connection",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "readConnection" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let reader = self?.connectionReader else {
        result(FlutterError(code: "unavailable", message: "App is shutting down.", details: nil))
        return
      }
      reader.read { result($0) }
    }
    connectionChannel = channel
  }
}

/// Answers `readConnection` on the `com.sun2.checkmywifi/connection` channel:
/// the current Wi-Fi as iOS reports it to this app, plus the location access
/// that decides whether iOS reports it at all, the proxy settings, and signs
/// of a VPN.
///
/// No Flutter plugin in this app exposes `NEHotspotNetwork.securityType`
/// (iOS 15+), which is the only way an iOS app can learn whether the joined
/// network is open, WEP, personal or enterprise. iOS releases it only to an
/// app with the Access Wi-Fi Information entitlement whose user granted
/// precise location.
///
/// The Dart contract is `ConnectionSnapshot.fromMap`. Every key is optional: a
/// value iOS will not give is left out, never filled with a default.
final class ConnectionReader {
  private lazy var locationManager = CLLocationManager()

  /// Called on the main thread; replies on the main thread.
  func read(reply: @escaping ([String: Any]) -> Void) {
    ConnectionReadSession(reply: reply).start(locationManager: locationManager)
  }
}

/// One read. Every callback hops to the main queue, so the state below is
/// only ever touched there; the session keeps itself alive until it replies.
private final class ConnectionReadSession {
  /// The Dart side gives up after 4 seconds; reply with what arrived by then.
  private static let deadline: TimeInterval = 2.5
  private static let tunnelPrefixes = ["utun", "ipsec", "ppp", "tap", "tun"]

  private let reply: ([String: Any]) -> Void
  private let queue = DispatchQueue(label: "com.sun2.checkmywifi.connection")
  private var out: [String: Any] = ["platform": "ios"]
  private var errors: [String] = []
  private var finished = false
  private var keepAlive: ConnectionReadSession?

  private var hotspot: NEHotspotNetwork?
  private var hotspotAnswered = false
  private let pathMonitor = NWPathMonitor()
  private let wifiMonitor = NWPathMonitor(requiredInterfaceType: .wifi)
  // Qualified: NetworkExtension also declares a deprecated Objective-C NWPath.
  private var path: Network.NWPath?
  private var wifiPath: Network.NWPath?

  init(reply: @escaping ([String: Any]) -> Void) {
    self.reply = reply
  }

  func start(locationManager: CLLocationManager) {
    keepAlive = self
    readLocation(locationManager)
    readProxySettings()

    NEHotspotNetwork.fetchCurrent { network in
      DispatchQueue.main.async {
        self.hotspot = network
        self.hotspotAnswered = true
        self.finishIfComplete()
      }
    }
    pathMonitor.pathUpdateHandler = { path in
      DispatchQueue.main.async {
        guard self.path == nil else { return }
        self.path = path
        self.finishIfComplete()
      }
    }
    wifiMonitor.pathUpdateHandler = { path in
      DispatchQueue.main.async {
        guard self.wifiPath == nil else { return }
        self.wifiPath = path
        self.finishIfComplete()
      }
    }
    pathMonitor.start(queue: queue)
    wifiMonitor.start(queue: queue)

    DispatchQueue.main.asyncAfter(deadline: .now() + Self.deadline) {
      self.finish()
    }
  }

  // MARK: - Sources

  private func readLocation(_ manager: CLLocationManager) {
    let status = manager.authorizationStatus
    let name: String?
    switch status {
    case .notDetermined: name = "notDetermined"
    case .restricted: name = "restricted"
    case .denied: name = "denied"
    case .authorizedWhenInUse: name = "authorizedWhenInUse"
    case .authorizedAlways: name = "authorizedAlways"
    @unknown default: name = nil
    }
    if let name { out["locationAuthorization"] = name }
    if status == .authorizedWhenInUse || status == .authorizedAlways {
      // Approximate location hides the Wi-Fi details from every app.
      out["preciseLocation"] = manager.accuracyAuthorization == .fullAccuracy
    }
  }

  /// The system proxy settings this app's traffic would use. The keys are the
  /// raw values of the kCFNetworkProxies* constants; the HTTPS ones are
  /// macOS-only constants, so literals are used throughout.
  private func readProxySettings() {
    guard let unmanaged = CFNetworkCopySystemProxySettings(),
      let settings = unmanaged.takeRetainedValue() as? [String: Any]
    else {
      errors.append("proxy: CFNetworkCopySystemProxySettings returned nothing")
      return
    }
    out["proxyKnown"] = true

    for scheme in ["HTTP", "HTTPS"] {
      guard Self.flag(settings["\(scheme)Enable"]),
        let host = settings["\(scheme)Proxy"] as? String, !host.isEmpty
      else { continue }
      let port = (settings["\(scheme)Port"] as? NSNumber)?.intValue ?? 0
      out["httpProxy"] = port > 0 ? "\(host):\(port)" : host
      break
    }
    if Self.flag(settings["ProxyAutoConfigEnable"]) {
      let url = (settings["ProxyAutoConfigURLString"] as? String) ?? ""
      let script = (settings["ProxyAutoConfigJavaScript"] as? String) ?? ""
      // The script can come inline instead of by URL. "Automatic" with
      // neither means the file is found by WPAD discovery.
      if !url.isEmpty {
        out["pacUrl"] = url
      } else if !script.isEmpty {
        out["pacUrl"] = "an inline script, not a URL"
      } else {
        out["pacUrl"] = "found by automatic discovery (WPAD)"
      }
    }
  }

  // MARK: - Reply

  private func finishIfComplete() {
    if hotspotAnswered && path != nil && wifiPath != nil { finish() }
  }

  private func finish() {
    guard !finished else { return }
    finished = true
    pathMonitor.cancel()
    wifiMonitor.cancel()
    pathMonitor.pathUpdateHandler = nil
    wifiMonitor.pathUpdateHandler = nil

    composeHotspot()
    composeWifiPresence()
    composeVpn()
    if !errors.isEmpty { out["errors"] = errors }

    reply(out)
    keepAlive = nil
  }

  private func composeHotspot() {
    guard hotspotAnswered else {
      errors.append("NEHotspotNetwork.fetchCurrent did not answer within \(Self.deadline)s")
      return
    }
    // Nil when location access, precise location or the entitlement is
    // missing, or when no Wi-Fi is joined; Dart says which from the fields
    // around it.
    out["hotspotFetched"] = hotspot != nil
    guard let network = hotspot else { return }
    if !network.ssid.isEmpty { out["ssid"] = network.ssid }
    if !network.bssid.isEmpty { out["bssid"] = network.bssid }
    if #available(iOS 15.0, *) {
      out["securityTypeCode"] = network.securityType.rawValue
    }
  }

  /// "Not on Wi-Fi" stops the scan, so it is said only when both path
  /// monitors answered and neither found a Wi-Fi interface; a missing hotspot
  /// alone proves nothing, since iOS withholds it for permission reasons.
  private func composeWifiPresence() {
    let pathHasWifi = path?.availableInterfaces.contains { $0.type == .wifi } ?? false
    if hotspot != nil || wifiPath?.status == .satisfied || pathHasWifi {
      out["onWifi"] = true
    } else if path != nil, wifiPath != nil {
      out["onWifi"] = false
    }
  }

  /// What carries this app's traffic by default, from the preferred
  /// interface of the default path, and whether that is a VPN.
  ///
  /// A VPN is reported only when the preferred interface is a tunnel: that is
  /// evidence the tunnel carries this app's traffic. A tunnel interface that
  /// merely exists, or that appears in the proxy scopes, is not enough,
  /// because iOS keeps utun and ipsec interfaces for its own services (Wi-Fi
  /// calling among them), and a false "VPN on" would wrongly reassure.
  private func composeVpn() {
    guard let path, let preferred = path.availableInterfaces.first else { return }
    let route: String
    switch preferred.type {
    case .wifi: route = "wifi"
    case .cellular: route = "cellular"
    case .wiredEthernet: route = "ethernet"
    case .other where Self.isTunnel(preferred.name): route = "vpn"
    default: route = "other"
    }
    out["defaultRoute"] = route

    switch route {
    case "vpn":
      out["vpnActive"] = true
      out["vpnEvidence"] =
        "iOS sends this app's traffic through the tunnel interface \(preferred.name)."
    case "wifi", "cellular", "ethernet":
      out["vpnActive"] = false
      out["vpnEvidence"] = "iOS sends this app's traffic over \(preferred.name), not through a VPN."
    default:
      break
    }
  }

  private static func isTunnel(_ name: String) -> Bool {
    tunnelPrefixes.contains { name.hasPrefix($0) }
  }

  private static func flag(_ value: Any?) -> Bool {
    (value as? NSNumber)?.boolValue ?? false
  }
}

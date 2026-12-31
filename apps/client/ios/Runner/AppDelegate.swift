import Flutter
import UIKit
import Network

private func workspaceDirectory() throws -> URL {
  let files = FileManager.default
  var url = try files.url(
    for: .applicationSupportDirectory, in: .userDomainMask,
    appropriateFor: nil, create: true
  )
  .appendingPathComponent("OnAgents", isDirectory: true)
  try files.createDirectory(at: url, withIntermediateDirectories: true)
  let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
  guard info.isDirectory == true, info.isSymbolicLink != true else { throw HarnessFailure.storage }
  try files.setAttributes(
    [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
    ofItemAtPath: url.path)
  var attributes = URLResourceValues()
  attributes.isExcludedFromBackup = true
  try url.setResourceValues(attributes)
  return url
}

@MainActor
private final class Suspension {
  private var task = UIBackgroundTaskIdentifier.invalid

  init() {
    task = UIApplication.shared.beginBackgroundTask(withName: "Close workspace") { [weak self] in
      self?.finish()
    }
  }

  func finish() {
    guard task != .invalid else { return }
    let active = task
    task = .invalid
    UIApplication.shared.endBackgroundTask(active)
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}

// Flutter's SafeArea uses the rectangular view insets. On a windowed iPad
// the system controls can instead occupy just the top-left corner. Request
// the vertical layout region on the window so the new inset cannot feed
// back into its own calculation, or hide the first navigation button.
@objc(OnAgentsViewController)
final class OnAgentsViewController: FlutterViewController {
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    #if compiler(>=6.2)
      if #available(iOS 26.0, *), let window = view.window,
        traitCollection.userInterfaceIdiom == .pad
      {
        let region = window.layoutGuide(for: .safeArea(cornerAdaptation: .vertical))
        let extra = max(0, region.layoutFrame.minY - window.safeAreaInsets.top)
        if additionalSafeAreaInsets.top != extra {
          additionalSafeAreaInsets.top = extra
        }
      }
    #endif
  }
}

// Only one application scene is enabled. A disconnect from an old scene
// must never close the new scene's writer, even on a rapid reconnection.
@MainActor
final class SceneDelegate: FlutterSceneDelegate {
  private static let harness = ForegroundHarness(systemName: { UIDevice.current.name }) { try workspaceDirectory() }
  private static weak var owner: SceneDelegate?
  private var channel: FlutterMethodChannel?
  private var github: GitHubChannel?
  fileprivate var nearby: NearbySession?
  fileprivate static var activeNearby: NearbySession? { owner?.nearby }

  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    guard let root = window?.rootViewController as? FlutterViewController else { return }
    github = GitHubChannel(root)
    nearby = NearbySession(root)
    if UIApplication.shared.applicationState != .background { activate() }
    channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/harness.v1", binaryMessenger: root.binaryMessenger)
    channel?.setMethodCallHandler { [weak self] call, reply in
      guard let self = self, self === SceneDelegate.owner else {
        return reply(FlutterError(code: "inactive", message: nil, details: nil))
      }
      let action: HarnessAction
      switch call.method {
      case "start" where call.arguments == nil:
        action = .restart
      case "exchange":
        guard let bytes = call.arguments as? FlutterStandardTypedData else {
          return reply(FlutterError(code: "invalid", message: nil, details: nil))
        }
        action = .exchange(bytes.data)
      case "start":
        return reply(FlutterError(code: "invalid", message: nil, details: nil))
      default:
        return reply(FlutterMethodNotImplemented)
      }
      SceneDelegate.harness.submit(action) { result in
        switch result {
        case .success(let bytes): reply(bytes.map { FlutterStandardTypedData(bytes: $0) })
        case .failure(let status):
          reply(FlutterError(code: status.rawValue, message: nil, details: nil))
        }
      }
    }
  }

  private func activate() {
    if Self.owner !== self {
      if Self.owner != nil { Self.harness.leave() }
      Self.owner = self
    }
    Self.harness.enter()
  }

  private func retire() {
    guard Self.owner === self else { return }
    nearby?.stop()
    Self.owner = nil
    let suspension = Suspension()
    Self.harness.leave { suspension.finish() }
  }

  override func sceneWillEnterForeground(_ scene: UIScene) {
    activate()
    super.sceneWillEnterForeground(scene)
  }

  override func sceneDidEnterBackground(_ scene: UIScene) {
    retire()
    super.sceneDidEnterBackground(scene)
  }

  override func sceneDidDisconnect(_ scene: UIScene) {
    channel?.setMethodCallHandler(nil)
    channel = nil
    github?.detach()
    github = nil
    nearby?.stop()
    nearby = nil
    retire()
    super.sceneDidDisconnect(scene)
  }
}

/// Bonjour results remain native endpoints. The app can only choose one of
/// the current Wi-Fi services. There is no arbitrary host or port argument.
@MainActor
private final class NearbySession {
  private let channel: FlutterMethodChannel
  private var browser: NWBrowser?
  private var entries: [String: NWEndpoint] = [:]
  private var selected: String?
  private var link: NWConnection?
  private var generation: Int = 0

  init(_ root: FlutterViewController) {
    channel = FlutterMethodChannel(
      name: "onagents/nearby.v1", binaryMessenger: root.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self else { return reply(nil) }
      if call.method == "settings" {
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
        return reply(nil)
      }
      if call.method == "stop" { self.stop(); return reply(nil) }
      guard UIApplication.shared.applicationState != .background,
        self === SceneDelegate.activeNearby else { return reply(false) }
      switch call.method {
      case "browse":
        self.browse()
      case "connect":
        guard let id = call.arguments as? String, let endpoint = self.entries[id] else {
          return reply(false)
        }
        self.connect(id, endpoint)
      case "drop":
        self.disconnect()
      case "write":
        guard let socket = self.link, let block = call.arguments as? FlutterStandardTypedData,
          (1...180061).contains(block.data.count) else { return reply(false) }
        var n = UInt32(block.data.count).bigEndian
        var packet = Data(bytes: &n, count: 4)
        packet.append(block.data)
        socket.send(content: packet, completion: .contentProcessed { [weak self, weak socket] result in
          guard let self, let socket, self.link === socket else { return reply(false) }
          if result != nil { self.disconnect(); return reply(false) }
          reply(true)
        })
        return
      default: return reply(FlutterMethodNotImplemented)
      }
      reply(true)
    }
  }

  func stop() {
    browser?.cancel()
    browser = nil
    entries.removeAll()
    disconnect()
  }

  private func disconnect() {
    link?.cancel()
    link = nil
    selected = nil
  }

  private func report(_ status: String) {
    channel.invokeMethod("route", arguments: [
      "status": status, "names": entries.keys.sorted(), "selected": selected ?? "",
      "generation": generation,
    ])
  }

  // All NW callbacks below are bound to .main. The MainActor assertions
  // also cover late browse and connection events after suspension.
  private func browse() {
    stop()
    let options = NWParameters.tcp
    options.prohibitedInterfaceTypes = [.cellular, .other]
    let search = NWBrowser(for: .bonjour(type: "_onagents._tcp", domain: "local."), using: options)
    browser = search
    search.stateUpdateHandler = { [weak self, weak search] state in
      MainActor.assumeIsolated {
        guard let self, let search, self.browser === search else { return }
        switch state {
        case .ready: self.report("watching")
        case .waiting(let error), .failed(let error):
          self.stop()
          if case .dns(let code) = error, code == -65570 {
            self.report("denied")
          } else {
            self.report("unavailable")
          }
        default: break
        }
      }
    }
    search.browseResultsChangedHandler = { [weak self, weak search] peers, _ in
      MainActor.assumeIsolated {
        guard let self, let search, self.browser === search else { return }
        var names: [String: NWEndpoint] = [:]
        var duplicates = Set<String>()
        for result in peers.prefix(32) {
          guard case .service(let id, _, _, _) = result.endpoint,
            id.utf8.count <= 63, id.hasPrefix("oa1-") else { continue }
          if names.updateValue(result.endpoint, forKey: id) != nil { duplicates.insert(id) }
        }
        for id in duplicates { names.removeValue(forKey: id) }
        if let selected = self.selected, names[selected] != self.entries[selected] {
          self.disconnect()
        }
        self.entries = names
        self.report("watching")
      }
    }
    search.start(queue: .main)
  }

  private func connect(_ id: String, _ endpoint: NWEndpoint) {
    disconnect()
    generation += 1
    selected = id
    let options = NWParameters.tcp
    options.prohibitedInterfaceTypes = [.cellular, .other]
    let socket = NWConnection(to: endpoint, using: options)
    link = socket
    socket.stateUpdateHandler = { [weak self, weak socket] state in
      MainActor.assumeIsolated {
        guard let self, let socket, self.link === socket else { return }
        switch state {
        case .ready:
          self.report("connected")
          self.receive(socket, length: nil)
        case .waiting, .failed, .cancelled:
          self.disconnect()
          self.report("lost")
        default: break
        }
      }
    }
    socket.start(queue: .main)
  }

  private func receive(_ socket: NWConnection, length: Int?) {
    let size = length ?? 4
    socket.receive(minimumIncompleteLength: size, maximumLength: size) { [weak self, weak socket] bytes, _, _, _ in
      MainActor.assumeIsolated {
        guard let self, let socket, self.link === socket else { return }
        guard let data = bytes, data.count == size else {
          self.disconnect()
          return self.report("lost")
        }
        if length == nil {
          let n = data.reduce(0) { ($0 << 8) | Int($1) }
          guard (1...180061).contains(n) else {
            self.disconnect()
            return self.report("lost")
          }
          return self.receive(socket, length: n)
        }
        // Only one frame is in flight across Flutter's queue at a time.
        self.channel.invokeMethod("frame", arguments: [
          "generation": self.generation, "data": FlutterStandardTypedData(bytes: data)
        ]) { [weak self, weak socket] accepted in
          guard let self, let socket, self.link === socket else { return }
          guard accepted as? Bool == true else {
            self.disconnect()
            return self.report("lost")
          }
          self.receive(socket, length: nil)
        }
      }
    }
  }
}

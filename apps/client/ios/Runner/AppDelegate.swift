import Flutter
import UIKit
import OSLog
@preconcurrency import UserNotifications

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
  private static let log = Logger(subsystem: "dev.looopmax.onagents", category: "Workspace")
  private var task = UIBackgroundTaskIdentifier.invalid
  var active: Bool { task != .invalid }

  init() {
    task = UIApplication.shared.beginBackgroundTask(withName: "Close workspace") { [weak self] in
      Self.log.error("Workspace background allowance expired")
      self?.finish()
    }
    if !active { Self.log.error("Workspace background allowance unavailable") }
  }

  func close(_ harness: ForegroundHarness) {
    let start = ProcessInfo.processInfo.systemUptime
    harness.leave { [self] in
      finish()
      let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
      Self.log.info("Workspace close finished in \(ms, privacy: .public) ms")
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
  private static let lifecycle = Logger(subsystem: "dev.looopmax.onagents", category: "Lifecycle")
  private static let harness = ForegroundHarness(systemName: { UIDevice.current.name }) { try workspaceDirectory() }
  private static weak var owner: SceneDelegate?
  private var channel: FlutterMethodChannel?
  private var suspension: Suspension?
  private var github: GitHubChannel?
  private var notifications: SystemNotificationBridge?

  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    guard let root = window?.rootViewController as? FlutterViewController else { return }
    github = GitHubChannel(root)
    Self.lifecycle.info("Scene connected pid=\(getpid())")
    for context in connectionOptions.urlContexts {
      github?.receive(context.url, notify: false)
    }
    notifications = SystemNotificationBridge(messenger: root.binaryMessenger)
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

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    let other = contexts.filter { context in
      guard context.url.scheme == GitHubURL.appScheme else { return true }
      github?.receive(context.url)
      return false
    }
    if !other.isEmpty { super.scene(scene, openURLContexts: other) }
  }

  private func activate() {
    if Self.owner !== self {
      if Self.owner != nil { Self.harness.leave() }
      Self.owner = self
    }
    Self.harness.enter()
  }

  // Reserve time before backgrounding, but keep the writer open through
  // transient interruptions such as the system sign-in confirmation.
  override func sceneWillResignActive(_ scene: UIScene) {
    if Self.owner === self && suspension?.active != true { suspension = Suspension() }
    super.sceneWillResignActive(scene)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    suspension?.finish()
    suspension = nil
    super.sceneDidBecomeActive(scene)
  }

  private func retire() {
    let reserved = suspension
    suspension = nil
    guard Self.owner === self else {
      reserved?.finish()
      return
    }
    Self.owner = nil
    // The completion retains its own allowance across a rapid foreground return.
    if let reserved, reserved.active {
      reserved.close(Self.harness)
    } else {
      Suspension().close(Self.harness)
    }
  }

  override func sceneWillEnterForeground(_ scene: UIScene) {
    Self.lifecycle.info("Foreground pid=\(getpid())")
    activate()
    super.sceneWillEnterForeground(scene)
  }

  override func sceneDidEnterBackground(_ scene: UIScene) {
    Self.lifecycle.info("Background pid=\(getpid())")
    retire()
    super.sceneDidEnterBackground(scene)
  }

  override func sceneDidDisconnect(_ scene: UIScene) {
    channel?.setMethodCallHandler(nil)
    channel = nil
    github?.detach()
    github = nil
    notifications?.detach()
    notifications = nil
    retire()
    super.sceneDidDisconnect(scene)
  }
}

@MainActor
private final class SystemNotificationBridge: NSObject, UNUserNotificationCenterDelegate {
  private static let enabledKey = "systemNotifications.enabled"
  private static let mutedKey = "systemNotifications.mutedThreads"
  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    center.delegate = self
    let channel = FlutterMethodChannel(
      name: "dev.looopmax.onagents/notifications.v1", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self else {
        reply(FlutterError(code: "inactive", message: nil, details: nil))
        return
      }
      switch call.method {
      case "state": self.readState(reply)
      case "requestPermission": self.requestPermission(reply)
      case "setEnabled":
        guard let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool else {
          reply(FlutterError(code: "invalid", message: "enabled is required", details: nil))
          return
        }
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        if !enabled { self.removeAll() }
        self.readState(reply)
      case "setMuted":
        guard let values = call.arguments as? [String: Any],
          let thread = values["threadId"] as? String, !thread.isEmpty,
          let muted = values["muted"] as? Bool
        else {
          reply(FlutterError(code: "invalid", message: "threadId and muted are required", details: nil))
          return
        }
        var threads = Set(UserDefaults.standard.stringArray(forKey: Self.mutedKey) ?? [])
        if muted { threads.insert(thread) } else { threads.remove(thread) }
        UserDefaults.standard.set(threads.sorted(), forKey: Self.mutedKey)
        if muted { self.remove(thread: thread) }
        self.readState(reply)
      case "showUnread":
        guard let values = call.arguments as? [String: Any],
          let thread = values["threadId"] as? String, !thread.isEmpty,
          let tail = values["tail"] as? Int, tail > 0
        else {
          reply(FlutterError(code: "invalid", message: "threadId and tail are required", details: nil))
          return
        }
        self.showUnread(thread: thread, tail: tail)
        reply(nil)
      case "openSettings":
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
          reply(FlutterError(code: "settings", message: "Settings URL unavailable", details: nil))
          return
        }
        UIApplication.shared.open(url) { opened in
          reply(opened ? nil : FlutterError(code: "settings", message: "Unable to open Settings", details: nil))
        }
      default: reply(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  func detach() {
    channel?.setMethodCallHandler(nil)
    channel = nil
    if center.delegate === self { center.delegate = nil }
  }

  private func readState(_ reply: @escaping FlutterResult) {
    center.getNotificationSettings { settings in
      Task { @MainActor in
        let authorization: String
        switch settings.authorizationStatus {
        case .notDetermined: authorization = "notDetermined"
        case .denied: authorization = "denied"
        case .authorized, .provisional, .ephemeral: authorization = "allowed"
        @unknown default: authorization = "denied"
        }
        reply([
          "authorization": authorization,
          "enabled": UserDefaults.standard.bool(forKey: Self.enabledKey),
          "mutedThreads": UserDefaults.standard.stringArray(forKey: Self.mutedKey) ?? [],
        ])
      }
    }
  }

  private func requestPermission(_ reply: @escaping FlutterResult) {
    center.requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
      Task { @MainActor [weak self] in self?.readState(reply) }
    }
  }

  private func showUnread(thread: String, tail: Int) {
    guard UserDefaults.standard.bool(forKey: Self.enabledKey),
      !(UserDefaults.standard.stringArray(forKey: Self.mutedKey) ?? []).contains(thread)
    else { return }
    center.getNotificationSettings { [weak self] settings in
      guard settings.authorizationStatus == .authorized ||
        settings.authorizationStatus == .provisional || settings.authorizationStatus == .ephemeral
      else { return }
      Task { @MainActor [weak self] in
        guard let self else { return }
        let content = UNMutableNotificationContent()
        content.title = "有新的群消息"
        content.body = "打开 OnAgents 查看未读消息"
        content.sound = .default
        content.userInfo = ["threadId": thread, "tail": tail]
        let request = UNNotificationRequest(
          identifier: "onagents.group.\(thread)", content: content, trigger: nil)
        try? await self.center.add(request)
      }
    }
  }

  private func remove(thread: String) {
    let identifier = "onagents.group.\(thread)"
    center.removePendingNotificationRequests(withIdentifiers: [identifier])
    center.removeDeliveredNotifications(withIdentifiers: [identifier])
  }

  private func removeAll() {
    center.getPendingNotificationRequests { [weak self] requests in
      let ids = requests.map(\.identifier).filter { $0.hasPrefix("onagents.group.") }
      Task { @MainActor [weak self] in
        self?.center.removePendingNotificationRequests(withIdentifiers: ids)
      }
    }
    center.getDeliveredNotifications { [weak self] requests in
      let ids = requests.map(\.request.identifier).filter { $0.hasPrefix("onagents.group.") }
      Task { @MainActor [weak self] in
        self?.center.removeDeliveredNotifications(withIdentifiers: ids)
      }
    }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }
}
